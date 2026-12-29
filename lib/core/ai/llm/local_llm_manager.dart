import 'dart:async';

import '../local_llm_adapter.dart';
import 'fllama_local_llm_runtime.dart';

typedef FllamaRuntimeFactory = LocalLlmRuntime Function(
  String modelPath,
  FllamaRuntimeOptions options,
  void Function(LlmRuntimeMetrics) onMetrics,
);

/// Owns one local-LLM runtime per process and serializes inference requests.
///
/// The native fllama backend is single-flight and cannot unload a model in
/// process, so changing the attached model disposes/cancels the old request and
/// creates one runtime for the new path. Queued requests that belonged to an
/// older model are dropped instead of running against the wrong weights.
class LocalLlmManager implements LocalLlmRuntime {
  LocalLlmManager({
    this.options = const FllamaRuntimeOptions(),
    FllamaRuntimeFactory? runtimeFactory,
  }) : _runtimeFactory =
           runtimeFactory ??
           ((path, options, onMetrics) => FllamaLocalLlmRuntime(
             modelPath: path,
             options: options,
             onMetrics: onMetrics,
           ));

  final FllamaRuntimeOptions options;
  final FllamaRuntimeFactory _runtimeFactory;

  LocalLlmRuntime? _runtime;
  String _modelPath = '';
  void Function(LlmRuntimeMetrics)? _onMetrics;
  Future<void> _tail = Future<void>.value();
  int _generation = 0;
  bool _disposed = false;

  void configure({
    required String modelPath,
    void Function(LlmRuntimeMetrics)? onMetrics,
  }) {
    if (_disposed) {
      return;
    }
    if (_modelPath == modelPath && _runtime != null) {
      _onMetrics = onMetrics;
      return;
    }
    _generation++;
    _runtime?.dispose();
    _modelPath = modelPath;
    _onMetrics = onMetrics;
    _runtime = modelPath.trim().isEmpty
        ? null
        : _runtimeFactory(
            modelPath,
            options,
            (metrics) => _onMetrics?.call(metrics),
          );
  }

  @override
  bool get isReady => !_disposed && (_runtime?.isReady ?? false);

  @override
  String? get loadedModelPath => _runtime?.loadedModelPath;

  @override
  Future<String?> completeJson({
    required String systemPrompt,
    required String userInput,
  }) {
    final runtime = _runtime;
    final generation = _generation;
    if (_disposed || runtime == null || !runtime.isReady) {
      return Future<String?>.value(null);
    }
    return _enqueue<String?>(() async {
      if (_disposed ||
          generation != _generation ||
          !identical(runtime, _runtime) ||
          !runtime.isReady) {
        return null;
      }
      return runtime.completeJson(
        systemPrompt: systemPrompt,
        userInput: userInput,
      );
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final previous = _tail;
    final gate = Completer<void>();
    _tail = gate.future;
    return previous.then((_) => action()).whenComplete(gate.complete);
  }

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _generation++;
    _runtime?.dispose();
    _runtime = null;
    _modelPath = '';
    _onMetrics = null;
  }
}
