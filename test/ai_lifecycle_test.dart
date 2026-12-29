import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rofin/core/ai/llm/fllama_local_llm_runtime.dart';
import 'package:rofin/core/ai/llm/llm_capability.dart';
import 'package:rofin/core/ai/llm/local_llm_manager.dart';
import 'package:rofin/core/ai/llm/resource_sampler.dart';
import 'package:rofin/core/ai/llm/runtime_platform.dart';
import 'package:rofin/core/ai/local_llm_adapter.dart';

const int _mib = 1024 * 1024;

class _FakeRuntime implements LocalLlmRuntime {
  _FakeRuntime(this.path, this.onMetrics);

  final String path;
  final void Function(LlmRuntimeMetrics)? onMetrics;
  final List<String> calls = <String>[];
  final List<Completer<String?>> gates = <Completer<String?>>[];
  int inFlight = 0;
  int maxInFlight = 0;
  bool disposed = false;
  bool ready = true;

  @override
  bool get isReady => ready && !disposed;

  @override
  String? get loadedModelPath => path;

  @override
  Future<String?> completeJson({
    required String systemPrompt,
    required String userInput,
  }) async {
    calls.add(userInput);
    inFlight++;
    if (inFlight > maxInFlight) {
      maxInFlight = inFlight;
    }
    final gate = Completer<String?>();
    gates.add(gate);
    try {
      return await gate.future;
    } finally {
      inFlight--;
    }
  }

  @override
  void dispose() {
    disposed = true;
  }
}

void main() {
  group('local LLM capability gate', () {
    const modelBytes = 800 * _mib;

    LlmCapabilityInfo evaluate({
      bool enabled = true,
      bool nativeSupported = true,
      bool abiSupported = true,
      String path = '/models/model.gguf',
      bool exists = true,
      bool valid = true,
      int? bytes = modelBytes,
      int? availableMemory = 4 * 1024 * _mib,
      int? freeStorage = 2 * 1024 * _mib,
    }) {
      return evaluateLocalLlmCapability(
        runtimeEnabledByBuild: enabled,
        nativeRuntimeSupported: nativeSupported,
        modelPath: path,
        modelFileExists: exists,
        validGgufFile: valid,
        modelFileBytes: bytes,
        availableMemoryBytes: availableMemory,
        totalMemoryBytes: 8 * 1024 * _mib,
        hostAbiSupported: abiSupported,
        abiName: 'arm64-v8a',
        freeStorageBytes: freeStorage,
      );
    }

    test('reports every gate status in priority order', () {
      expect(
        evaluate(enabled: false).status,
        LocalLlmAvailability.disabledByBuild,
      );
      expect(
        evaluate(nativeSupported: false).status,
        LocalLlmAvailability.unsupportedDevice,
      );
      expect(
        evaluate(abiSupported: false).status,
        LocalLlmAvailability.unsupportedDevice,
      );
      expect(evaluate(path: '').status, LocalLlmAvailability.noModel);
      expect(
        evaluate(exists: false, bytes: null).status,
        LocalLlmAvailability.missingModel,
      );
      expect(evaluate(valid: false).status, LocalLlmAvailability.invalidModel);
      final lowMemory = evaluate(availableMemory: 512 * _mib);
      expect(lowMemory.status, LocalLlmAvailability.lowMemory);
      expect(lowMemory.requiredMemoryBytes, requiredLlmMemoryBytes(modelBytes));
      expect(
        evaluate(freeStorage: 32 * _mib).status,
        LocalLlmAvailability.insufficientStorage,
      );
      final ready = evaluate();
      expect(ready.status, LocalLlmAvailability.ready);
      expect(ready.isReady, isTrue);
      expect(ready.abiName, 'arm64-v8a');
    });

    test('missing memory and storage probes do not block ready', () {
      final ready = evaluate(availableMemory: null, freeStorage: null);
      expect(ready.status, LocalLlmAvailability.ready);
    });
  });

  group('LocalLlmManager', () {
    test('serializes requests through one runtime', () async {
      final created = <_FakeRuntime>[];
      final manager = LocalLlmManager(
        runtimeFactory: (path, options, onMetrics) {
          final runtime = _FakeRuntime(path, onMetrics);
          created.add(runtime);
          return runtime;
        },
      );
      addTearDown(manager.dispose);

      manager.configure(modelPath: '/models/a.gguf');
      expect(manager.isReady, isTrue);
      expect(manager.loadedModelPath, '/models/a.gguf');
      expect(created, hasLength(1));

      final first = manager.completeJson(
        systemPrompt: 'sys',
        userInput: 'first',
      );
      final second = manager.completeJson(
        systemPrompt: 'sys',
        userInput: 'second',
      );
      await Future<void>.delayed(Duration.zero);
      expect(created.single.calls, <String>['first']);

      created.single.gates[0].complete('one');
      expect(await first, 'one');
      await Future<void>.delayed(Duration.zero);
      expect(created.single.calls, <String>['first', 'second']);
      expect(created.single.maxInFlight, 1);

      created.single.gates[1].complete('two');
      expect(await second, 'two');
    });

    test(
      'switching models disposes the old runtime and drops stale queue',
      () async {
        final created = <_FakeRuntime>[];
        final manager = LocalLlmManager(
          runtimeFactory: (path, options, onMetrics) {
            final runtime = _FakeRuntime(path, onMetrics);
            created.add(runtime);
            return runtime;
          },
        );
        addTearDown(manager.dispose);

        manager.configure(modelPath: '/models/a.gguf');
        final oldFirst = manager.completeJson(
          systemPrompt: 'sys',
          userInput: 'stale-one',
        );
        final oldQueued = manager.completeJson(
          systemPrompt: 'sys',
          userInput: 'stale-two',
        );
        await Future<void>.delayed(Duration.zero);
        expect(created, hasLength(1));

        manager.configure(modelPath: '/models/b.gguf');
        expect(created[0].disposed, isTrue);
        expect(created, hasLength(2));
        expect(manager.loadedModelPath, '/models/b.gguf');

        created[0].gates[0].complete('old-response');
        expect(await oldFirst, 'old-response');
        expect(await oldQueued, isNull);
        await Future<void>.delayed(Duration.zero);
        expect(created[0].calls, <String>['stale-one']);

        final fresh = manager.completeJson(
          systemPrompt: 'sys',
          userInput: 'new',
        );
        await Future<void>.delayed(Duration.zero);
        expect(created[1].calls, <String>['new']);
        created[1].gates[0].complete('new-response');
        expect(await fresh, 'new-response');
      },
    );

    test('reconfiguring the same model keeps the existing runtime', () {
      final created = <_FakeRuntime>[];
      final manager = LocalLlmManager(
        runtimeFactory: (path, options, onMetrics) {
          final runtime = _FakeRuntime(path, onMetrics);
          created.add(runtime);
          return runtime;
        },
      );
      addTearDown(manager.dispose);
      manager.configure(modelPath: '/models/a.gguf');
      manager.configure(modelPath: '/models/a.gguf');
      expect(created, hasLength(1));
      expect(created.single.disposed, isFalse);
    });

    test('dispose rejects queued and future work', () async {
      final created = <_FakeRuntime>[];
      final manager = LocalLlmManager(
        runtimeFactory: (path, options, onMetrics) {
          final runtime = _FakeRuntime(path, onMetrics);
          created.add(runtime);
          return runtime;
        },
      );
      manager.configure(modelPath: '/models/a.gguf');
      final queued = manager.completeJson(
        systemPrompt: 'sys',
        userInput: 'queued',
      );
      manager.dispose();
      expect(await queued, isNull);
      expect(created.single.disposed, isTrue);
      expect(
        await manager.completeJson(systemPrompt: 'sys', userInput: 'after'),
        isNull,
      );
    });
  });

  group('AiResourceSampler', () {
    test('computes process CPU delta and reports memory', () {
      var now = DateTime.utc(2026, 12, 30, 12);
      var cpuSeconds = 10.0;
      final sampler = AiResourceSampler(
        now: () => now,
        readCpuSeconds: () => cpuSeconds,
        readRssBytes: () => 200 * _mib,
        readMaxRssBytes: () => 320 * _mib,
        readAvailableMemoryBytes: () => 1500 * _mib,
        readTotalMemoryBytes: () => 4096 * _mib,
      );

      final first = sampler.sample(gpuLayers: 0);
      expect(first.cpuPercent, isNull);
      expect(first.rssBytes, 200 * _mib);
      expect(first.maxRssBytes, 320 * _mib);
      expect(first.availableMemoryBytes, 1500 * _mib);
      expect(first.totalMemoryBytes, 4096 * _mib);
      expect(first.gpuOffloadEnabled, isFalse);

      now = now.add(const Duration(seconds: 2));
      cpuSeconds += 0.5;
      final second = sampler.sample(gpuLayers: 8);
      expect(second.cpuPercent, closeTo(25.0, 0.001));
      expect(second.gpuOffloadEnabled, isTrue);
    });

    test('ignores missing or regressed CPU readings', () {
      var now = DateTime.utc(2026, 12, 30, 12);
      double? cpuSeconds = 5.0;
      final sampler = AiResourceSampler(
        now: () => now,
        readCpuSeconds: () => cpuSeconds,
        readRssBytes: () => null,
        readMaxRssBytes: () => null,
        readAvailableMemoryBytes: () => null,
        readTotalMemoryBytes: () => null,
      );
      expect(sampler.sample().cpuPercent, isNull);
      now = now.add(const Duration(seconds: 1));
      cpuSeconds = 5.5;
      expect(sampler.sample().cpuPercent, closeTo(50.0, 0.001));
      now = now.add(const Duration(seconds: 1));
      cpuSeconds = 5.0;
      expect(sampler.sample().cpuPercent, isNull);
      now = now.add(const Duration(seconds: 1));
      cpuSeconds = 5.4;
      expect(sampler.sample().cpuPercent, closeTo(40.0, 0.001));
    });
  });

  test('GGUF validation checks magic bytes and minimum size', () {
    final dir = Directory.systemTemp.createTempSync('rofin_gguf_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final valid = File('${dir.path}/valid.gguf')
      ..writeAsBytesSync(<int>[
        0x47,
        0x47,
        0x55,
        0x46,
        ...List<int>.filled(1024 * 1024, 0),
      ]);
    final badMagic = File(
      '${dir.path}/bad.gguf',
    )..writeAsBytesSync(<int>[0x7b, 0x7d, ...List<int>.filled(1024 * 1024, 0)]);
    final tooSmall = File('${dir.path}/small.gguf')
      ..writeAsBytesSync(<int>[0x47, 0x47, 0x55, 0x46, 0, 0]);

    expect(isValidGgufModelFile(valid.path), isTrue);
    expect(isValidGgufModelFile(badMagic.path), isFalse);
    expect(isValidGgufModelFile(tooSmall.path), isFalse);
    expect(isValidGgufModelFile('${dir.path}/missing.gguf'), isFalse);
  });

  test('LlmRuntimeMetrics survives persistence round-trip', () {
    final metrics = LlmRuntimeMetrics(
      timeToFirstToken: const Duration(milliseconds: 120),
      totalTime: const Duration(seconds: 2),
      promptTokens: 400,
      completionTokens: 32,
      tokensPerSecond: 16.5,
      rssBeforeBytes: 120 * _mib,
      rssAfterBytes: 180 * _mib,
      maxRssBytes: 220 * _mib,
      error: null,
      gpuLayers: 0,
      recordedAt: DateTime.utc(2026, 12, 30, 12, 30),
    );
    final restored = LlmRuntimeMetrics.fromMap(metrics.toMap());
    expect(restored, isNotNull);
    expect(restored!.promptTokens, 400);
    expect(restored.completionTokens, 32);
    expect(restored.tokensPerSecond, 16.5);
    expect(restored.maxRssBytes, 220 * _mib);
    expect(restored.timeToFirstToken, const Duration(milliseconds: 120));
    expect(restored.recordedAt, DateTime.utc(2026, 12, 30, 12, 30));
  });
}
