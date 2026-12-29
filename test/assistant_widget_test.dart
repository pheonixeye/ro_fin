import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rofin/app.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/assistant_settings.dart';
import 'package:rofin/core/ai/offline_voice_service.dart';
import 'package:rofin/core/database/app_database.dart';
import 'package:rofin/core/database/hive_list_repository.dart';
import 'package:rofin/core/database/seed_service.dart';
import 'package:rofin/core/models/app_settings.dart';
import 'package:rofin/core/models/enums.dart';
import 'package:rofin/core/models/txn.dart';
import 'package:rofin/core/providers/app_providers.dart';
import 'package:rofin/core/security/auth_service.dart';
import 'package:rofin/core/services/external_link_service.dart';
import 'package:rofin/core/services/floating_assistant_service.dart';
import 'package:rofin/core/theme/app_theme.dart';
import 'package:rofin/core/utils/date_utils.dart';
import 'package:rofin/features/assistant/assistant_controller.dart';
import 'package:rofin/features/assistant/assistant_resource_monitor.dart';
import 'package:rofin/features/assistant/assistant_screen.dart';
import 'package:rofin/features/assistant/quick_assistant_host.dart';
import 'package:rofin/features/lock/lock_screen.dart';
import 'package:rofin/features/reports/reports_screen.dart';
import 'package:rofin/l10n/generated/app_localizations.dart';

class _FakeVoiceBackend implements VoiceSttBackend {
  _FakeVoiceBackend(this.transcript);

  final String transcript;
  final StreamController<double> _ampController =
      StreamController<double>.broadcast();
  bool started = false;
  bool stopped = false;

  @override
  Stream<double> get amplitudeStream => _ampController.stream;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<void> prepareModel(AssistantConfig config) async {}

  @override
  Future<void> startRecording() async {
    started = true;
    _ampController.add(0.6);
  }

  @override
  Future<VoiceTranscriptionResult> stopAndTranscribe(
    AssistantConfig config,
  ) async {
    stopped = true;
    return VoiceTranscriptionResult(
      text: transcript,
      duration: const Duration(seconds: 2),
    );
  }

  @override
  Future<void> cancelRecording() async {}

  @override
  Future<void> dispose() async {
    await _ampController.close();
  }
}

/// In-memory transactions for widget tests. Hive writes complete on disk
/// asynchronously and can outlive the fake test clock; the UI flow does not
/// need that I/O to verify confirmation and undo.
class _MemoryTransactionsRepository extends HiveListRepository<Txn> {
  _MemoryTransactionsRepository(Box<dynamic> box)
    : super(
        box: box,
        fromMap: Txn.fromMap,
        toMap: (txn) => txn.toMap(),
        idOf: (txn) => txn.id,
      );

  final List<Txn> _items = <Txn>[];
  final StreamController<List<Txn>> _updates =
      StreamController<List<Txn>>.broadcast();

  void _emit() {
    if (!_updates.isClosed) {
      _updates.add(getAll());
    }
  }

  Future<void> dispose() => _updates.close();

  @override
  List<Txn> getAll() => List<Txn>.unmodifiable(_items);

  @override
  Txn? getById(String id) {
    for (final item in _items) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  @override
  Stream<List<Txn>> watchAll() async* {
    yield getAll();
    yield* _updates.stream;
  }

  @override
  Future<void> put(Txn item) async {
    _items.removeWhere((txn) => txn.id == item.id);
    _items.add(item);
    _emit();
  }

  @override
  Future<void> putAll(Iterable<Txn> items) async {
    for (final item in items) {
      _items.removeWhere((txn) => txn.id == item.id);
      _items.add(item);
    }
    _emit();
  }

  @override
  Future<void> delete(String id) async {
    _items.removeWhere((txn) => txn.id == id);
    _emit();
  }

  @override
  Future<void> clear() async {
    _items.clear();
    _emit();
  }

  @override
  int get length => _items.length;
}

class _TestAssistantConfigController extends AssistantConfigController {
  _TestAssistantConfigController(this._initial);

  final AssistantConfig _initial;

  @override
  AssistantConfig build() => _initial;
}

class _MemoryAssistantConfigRepository extends AssistantConfigRepository {
  _MemoryAssistantConfigRepository(super.box, this.value);

  AssistantConfig value;

  @override
  AssistantConfig load() => value;

  @override
  Future<void> save(AssistantConfig config) async {
    value = config;
  }
}

class _FakeFloatingAssistantPlatform implements FloatingAssistantPlatform {
  _FakeFloatingAssistantPlatform({this.permissionGranted = false});

  @override
  bool get isSupported => true;
  bool permissionGranted;

  int startCalls = 0;
  int stopCalls = 0;
  int exitCalls = 0;
  bool pendingQuickVoice = false;

  Future<void> Function(FloatingAssistantEvent event)? _handler;

  @override
  Future<bool> isOverlayPermissionGranted() async => permissionGranted;

  @override
  Future<bool> requestOverlayPermission() async {
    permissionGranted = true;
    return true;
  }

  @override
  Future<bool> startBubble() async {
    if (!permissionGranted) {
      return false;
    }
    startCalls++;
    return true;
  }

  @override
  Future<void> stopBubble() async {
    stopCalls++;
  }

  @override
  Future<bool> consumePendingQuickVoice() async {
    final pending = pendingQuickVoice;
    pendingQuickVoice = false;
    return pending;
  }

  @override
  Future<void> exitQuickVoice() async {
    exitCalls++;
  }

  @override
  void setEventHandler(
    Future<void> Function(FloatingAssistantEvent event)? handler,
  ) {
    _handler = handler;
  }

  @override
  void dispose() {
    _handler = null;
  }

  Future<void> emit(FloatingAssistantEvent event) async {
    await _handler?.call(event);
  }
}

class _FakeAuthService extends AuthService {
  int calls = 0;

  @override
  bool get isPreviewBypass => false;

  @override
  Future<AuthOutcome> authenticate(String reason) async {
    calls++;
    return AuthOutcome.success;
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late _MemoryTransactionsRepository txns;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('rofin_assistant_test_');
    Hive.init(tempDir.path);
    db = await AppDatabase.open(Uint8List(32));
    txns = _MemoryTransactionsRepository(db.transactionsBox);
    await db.settingsBox.put(
      'app',
      const AppSettings(
        locale: 'en',
        onboardingComplete: true,
        lockEnabled: false,
      ).toMap(),
    );
    await SeedService.ensureSeeded(
      spacesBox: db.spacesBox,
      accountsBox: db.accountsBox,
      categoriesBox: db.categoriesBox,
      currencyCode: 'EGP',
    );
  });

  tearDown(() async {
    await txns.dispose();
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildApp({
    required VoiceSttBackend voiceBackend,
    AssistantConfig? configOverride,
    AssistantConfigRepository? configRepository,
    FloatingAssistantPlatform? floatingPlatform,
    ExternalLinkOpener? linkOpener,
    AuthService? authService,
    bool withQuickHost = false,
    bool withLockGate = false,
    Locale locale = const Locale('en'),
    Widget? home,
  }) {
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        transactionsRepositoryProvider.overrideWithValue(txns),
        voiceSttBackendProvider.overrideWithValue(voiceBackend),
        if (linkOpener != null)
          externalLinkOpenerProvider.overrideWithValue(linkOpener),
        if (floatingPlatform != null)
          floatingAssistantPlatformProvider.overrideWithValue(floatingPlatform),
        if (authService != null)
          authServiceProvider.overrideWithValue(authService),
        if (configRepository != null)
          assistantConfigRepositoryProvider.overrideWithValue(configRepository),
        if (configOverride != null && configRepository == null)
          assistantConfigProvider.overrideWith(
            () => _TestAssistantConfigController(configOverride),
          ),
      ],
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: AppTheme.light(locale.languageCode),
        darkTheme: AppTheme.dark(locale.languageCode),
        builder: withQuickHost || withLockGate
            ? (context, child) {
                Widget content = child ?? const SizedBox.shrink();
                if (withLockGate) {
                  content = LockGate(child: content);
                }
                if (withQuickHost) {
                  content = QuickAssistantHost(child: content);
                }
                return content;
              }
            : null,
        home: home ?? const AssistantScreen(),
      ),
    );
  }

  testWidgets('text command previews, confirms, and undoes an expense', (
    WidgetTester tester,
  ) async {
    final voice = _FakeVoiceBackend('');
    await tester.pumpWidget(buildApp(voiceBackend: voice));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).last,
      'Spent 150 on coffee from cash personal',
    );
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Confirm & save'), findsOneWidget);
    expect(txns.length, 0);

    await tester.ensureVisible(find.text('Confirm & save'));
    await tester.tap(find.text('Confirm & save'));
    await tester.pumpAndSettle();

    expect(txns.length, 1);
    expect(find.text('Saved to transactions'), findsOneWidget);

    await tester.ensureVisible(find.text('Undo'));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(txns.length, 0);
  });

  testWidgets('voice command uses offline STT backend and previews add', (
    WidgetTester tester,
  ) async {
    final fakeModel = File('${tempDir.path}/encoder.onnx')
      ..writeAsBytesSync(<int>[1]);
    final fakeDecoder = File('${tempDir.path}/decoder.onnx')
      ..writeAsBytesSync(<int>[1]);
    final fakeTokens = File('${tempDir.path}/tokens.txt')
      ..writeAsStringSync('a 0\n');

    final voice = _FakeVoiceBackend('Spent 95 on groceries from cash');
    final config = AssistantConfig(
      sttModelType: OfflineSttModelType.whisper,
      sttEncoderPath: fakeModel.path,
      sttDecoderPath: fakeDecoder.path,
      sttTokensPath: fakeTokens.path,
    );

    await tester.pumpWidget(
      buildApp(voiceBackend: voice, configOverride: config),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.mic));
    await tester.pump();
    expect(voice.started, isTrue);
    expect(find.text('Stop & transcribe'), findsOneWidget);

    await tester.tap(find.text('Stop & transcribe'));
    await tester.pumpAndSettle();

    final state = ProviderScope.containerOf(
      tester.element(find.byType(AssistantScreen)),
    ).read(assistantProvider);
    expect(voice.stopped, isTrue);
    expect(
      state.messages.any((m) => m.text == 'Spent 95 on groceries from cash'),
      isTrue,
    );
    expect(find.text('Confirm & save'), findsOneWidget);
  });

  testWidgets('hybrid mode warns when the local LLM is unavailable', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      buildApp(
        voiceBackend: _FakeVoiceBackend(''),
        configOverride: const AssistantConfig(
          engineMode: AiEngineMode.hybridLocalLlm,
        ),
      ),
    );
    await tester.pumpAndSettle();

    const warning =
        'Local LLM unavailable — using built-in NLU. Tap to check settings.';
    expect(find.text(warning), findsOneWidget);

    await tester.tap(find.text(warning));
    await tester.pumpAndSettle();
    expect(find.text('Local AI & Voice Models'), findsOneWidget);
  });

  testWidgets('assistant shows device usage monitor and expands details', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp(voiceBackend: _FakeVoiceBackend('')));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantResourceMonitor), findsOneWidget);
    expect(find.text('Device usage'), findsOneWidget);
    expect(find.text('CPU only'), findsOneWidget);

    final toggle = find.byKey(const ValueKey('assistant-resources-toggle'));
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.textContaining('Peak:'), findsOneWidget);
    expect(find.textContaining('System:'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(toggle);
    await tester.pump();
  });

  testWidgets(
    'delete command previews matching transaction and deletes on confirm',
    (WidgetTester tester) async {
      final voice = _FakeVoiceBackend('');
      await tester.pumpWidget(buildApp(voiceBackend: voice));
      await tester.pumpAndSettle();

      // First add a transaction via assistant
      await tester.enterText(find.byType(TextField).last, 'Spent 80 on taxi');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Confirm & save'));
      await tester.tap(find.text('Confirm & save'));
      await tester.pumpAndSettle();
      expect(txns.length, 1);

      // Let the "Transaction saved" snackbar expire so it does not cover the
      // input dock on the next tap.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Ask to delete last expense
      await tester.enterText(
        find.byType(TextField).last,
        'Delete my last expense',
      );
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Delete selected'));
      expect(find.text('Delete selected'), findsOneWidget);
      await tester.tap(find.text('Delete selected'));
      await tester.pumpAndSettle();

      expect(txns.length, 0);
      expect(find.text('Deleted 1 transaction'), findsOneWidget);
    },
  );

  testWidgets('speech model download links open in the external browser', (
    WidgetTester tester,
  ) async {
    final opened = <Uri>[];
    final voice = _FakeVoiceBackend('');
    await tester.pumpWidget(
      buildApp(
        voiceBackend: voice,
        linkOpener: (uri) async {
          opened.add(uri);
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.tune_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Download models'), findsOneWidget);
    expect(find.text('Whisper Base'), findsOneWidget);
    expect(find.text('Download page'), findsWidgets);

    final whisperLink = find.byKey(const ValueKey('model-link-whisper_base'));
    await tester.ensureVisible(whisperLink);
    await tester.tap(whisperLink);
    await tester.pumpAndSettle();

    expect(opened, hasLength(1));
    expect(
      opened.single.toString(),
      'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base',
    );
  });

  testWidgets('hybrid mode shows local LLM download links', (
    WidgetTester tester,
  ) async {
    final opened = <Uri>[];
    final voice = _FakeVoiceBackend('');
    await tester.pumpWidget(
      buildApp(
        voiceBackend: voice,
        configOverride: const AssistantConfig(
          engineMode: AiEngineMode.hybridLocalLlm,
        ),
        linkOpener: (uri) async {
          opened.add(uri);
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.tune_outlined));
    await tester.pumpAndSettle();

    expect(find.text('LFM2.5 350M (Q4_0)'), findsOneWidget);
    expect(find.text('Qwen3 0.6B (Q4_K_M)'), findsOneWidget);

    final lfmLink = find.byKey(const ValueKey('model-link-lfm25_350m_q4'));
    await tester.ensureVisible(lfmLink);
    await tester.tap(lfmLink);
    await tester.pumpAndSettle();

    expect(
      opened.single.toString(),
      'https://huggingface.co/LiquidAI/LFM2.5-350M-GGUF',
    );
  });

  testWidgets('failed model link launch shows a message', (
    WidgetTester tester,
  ) async {
    final voice = _FakeVoiceBackend('');
    await tester.pumpWidget(
      buildApp(voiceBackend: voice, linkOpener: (uri) async => false),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.tune_outlined));
    await tester.pumpAndSettle();
    final whisperLink = find.byKey(const ValueKey('model-link-whisper_base'));
    await tester.ensureVisible(whisperLink);
    await tester.tap(whisperLink);
    await tester.pumpAndSettle();

    expect(find.text('Could not open the download page.'), findsOneWidget);
  });

  AssistantConfig whisperConfig({bool floatingAssistantEnabled = false}) {
    final encoder = File('${tempDir.path}/encoder.onnx')
      ..writeAsBytesSync(<int>[1]);
    final decoder = File('${tempDir.path}/decoder.onnx')
      ..writeAsBytesSync(<int>[1]);
    final tokens = File('${tempDir.path}/tokens.txt')
      ..writeAsStringSync('a 0\n');
    return AssistantConfig(
      sttModelType: OfflineSttModelType.whisper,
      sttEncoderPath: encoder.path,
      sttDecoderPath: decoder.path,
      sttTokensPath: tokens.path,
      floatingAssistantEnabled: floatingAssistantEnabled,
    );
  }

  AssistantConfig tinyAsrConfig() {
    final model = File('${tempDir.path}/ar.tzf')..writeAsBytesSync(<int>[1]);
    final vad = File('${tempDir.path}/silero_vad.onnx')
      ..writeAsBytesSync(<int>[1]);
    return AssistantConfig(
      sttModelType: OfflineSttModelType.tinyAsr,
      sttSingleModelPath: model.path,
      sttVadPath: vad.path,
      sttLanguage: 'ar',
    );
  }

  testWidgets('TinyASR option and download link appear in assistant settings', (
    WidgetTester tester,
  ) async {
    final opened = <Uri>[];
    final voice = _FakeVoiceBackend('');
    await tester.pumpWidget(
      buildApp(
        voiceBackend: voice,
        configOverride: tinyAsrConfig(),
        linkOpener: (uri) async {
          opened.add(uri);
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.tune_outlined));
    await tester.pumpAndSettle();

    expect(find.text('ar.tzf · TinyASR'), findsOneWidget);
    expect(
      find.textContaining('TinyASR recognizes one language'),
      findsOneWidget,
    );
    expect(find.text('TinyASR Arabic (INT4)'), findsOneWidget);
    expect(find.text('TinyASR English (INT4)'), findsOneWidget);

    final link = find.byKey(const ValueKey('model-link-tinyasr_ar'));
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();

    expect(opened, hasLength(1));
    expect(
      opened.single.toString(),
      'https://huggingface.co/TelegramMessenger/TinyASR/blob/main/models/ar.tzf.gz',
    );
  });

  testWidgets(
    'floating assistant setting requests permission and starts bubble',
    (WidgetTester tester) async {
      final voice = _FakeVoiceBackend('');
      final platform = _FakeFloatingAssistantPlatform(permissionGranted: false);
      final repo = _MemoryAssistantConfigRepository(
        db.settingsBox,
        whisperConfig(),
      );
      await tester.pumpWidget(
        buildApp(
          voiceBackend: voice,
          configRepository: repo,
          floatingPlatform: platform,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.tune_outlined));
      await tester.pumpAndSettle();

      expect(find.text('Floating assistant button'), findsOneWidget);
      final switchFinder = find.byKey(
        const ValueKey('floating-assistant-switch'),
      );
      await tester.ensureVisible(switchFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(switchFinder).value, isFalse);

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(platform.startCalls, 1);
      expect(repo.value.floatingAssistantEnabled, isTrue);
      expect(tester.widget<Switch>(switchFinder).value, isTrue);

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(platform.stopCalls, 1);
      expect(repo.value.floatingAssistantEnabled, isFalse);
      expect(tester.widget<Switch>(switchFinder).value, isFalse);
    },
  );

  testWidgets('floating assistant requires a configured voice model', (
    WidgetTester tester,
  ) async {
    final voice = _FakeVoiceBackend('');
    final platform = _FakeFloatingAssistantPlatform(permissionGranted: true);
    final repo = _MemoryAssistantConfigRepository(
      db.settingsBox,
      const AssistantConfig(),
    );
    await tester.pumpWidget(
      buildApp(
        voiceBackend: voice,
        configRepository: repo,
        floatingPlatform: platform,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.tune_outlined));
    await tester.pumpAndSettle();
    final switchFinder = find.byKey(
      const ValueKey('floating-assistant-switch'),
    );
    await tester.ensureVisible(switchFinder);
    await tester.pumpAndSettle();
    await tester.tap(switchFinder);
    await tester.pumpAndSettle();

    expect(platform.startCalls, 0);
    expect(repo.value.floatingAssistantEnabled, isFalse);
    expect(
      find.text(
        'Set up a speech model first, then enable the floating button.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'floating bubble opens quick assistant and confirms a transaction',
    (WidgetTester tester) async {
      final voice = _FakeVoiceBackend('Spent 95 on groceries from cash');
      final platform = _FakeFloatingAssistantPlatform(permissionGranted: true);
      await tester.pumpWidget(
        buildApp(
          voiceBackend: voice,
          configOverride: whisperConfig(),
          floatingPlatform: platform,
          withQuickHost: true,
        ),
      );
      await tester.pumpAndSettle();

      platform.pendingQuickVoice = true;
      await platform.emit(FloatingAssistantEvent.quickVoiceRequested);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byKey(const ValueKey('quick-assistant-panel')),
        findsOneWidget,
      );
      expect(find.text('Quick assistant'), findsOneWidget);
      expect(voice.started, isTrue);
      expect(
        find.byKey(const ValueKey('quick-assistant-stop')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('quick-assistant-stop')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(voice.stopped, isTrue);
      expect(txns.length, 0);
      final confirm = find.text('Confirm & save');
      expect(confirm, findsOneWidget);
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(txns.length, 1);

      await tester.tap(find.byKey(const ValueKey('quick-assistant-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(platform.exitCalls, 1);
      expect(find.byKey(const ValueKey('quick-assistant-panel')), findsNothing);
    },
  );

  testWidgets(
    'pending quick request shows setup hint and supports back event',
    (WidgetTester tester) async {
      final voice = _FakeVoiceBackend('Spent 10 on coffee');
      final platform = _FakeFloatingAssistantPlatform(permissionGranted: true)
        ..pendingQuickVoice = true;
      await tester.pumpWidget(
        buildApp(
          voiceBackend: voice,
          configOverride: const AssistantConfig(),
          floatingPlatform: platform,
          withQuickHost: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('quick-assistant-panel')),
        findsOneWidget,
      );
      expect(
        find.text(
          'Set up a voice model in Fahim Afandi settings before using the quick assistant.',
        ),
        findsOneWidget,
      );
      expect(voice.started, isFalse);

      await platform.emit(FloatingAssistantEvent.quickVoiceBackPressed);
      await tester.pumpAndSettle();

      expect(platform.exitCalls, 1);
      expect(find.byKey(const ValueKey('quick-assistant-panel')), findsNothing);
    },
  );

  testWidgets('cold quick-assistant launch skips the app lock prompt', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(
      () => db.settingsBox.put(
        'app',
        const AppSettings(
          locale: 'en',
          onboardingComplete: true,
          lockEnabled: true,
        ).toMap(),
      ),
    );
    final auth = _FakeAuthService();
    final voice = _FakeVoiceBackend('Spent 15 on coffee from cash');
    final platform = _FakeFloatingAssistantPlatform(permissionGranted: true)
      ..pendingQuickVoice = true;
    await tester.pumpWidget(
      buildApp(
        voiceBackend: voice,
        configOverride: whisperConfig(),
        floatingPlatform: platform,
        authService: auth,
        withQuickHost: true,
        withLockGate: true,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));

    expect(auth.calls, 0);
    expect(find.byType(LockScreen), findsNothing);
    expect(find.byKey(const ValueKey('quick-assistant-panel')), findsOneWidget);
    expect(voice.started, isTrue);
  });

  testWidgets('normal app launch still requests device unlock', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(
      () => db.settingsBox.put(
        'app',
        const AppSettings(
          locale: 'en',
          onboardingComplete: true,
          lockEnabled: true,
        ).toMap(),
      ),
    );
    final auth = _FakeAuthService();
    final platform = _FakeFloatingAssistantPlatform(permissionGranted: true);
    await tester.pumpWidget(
      buildApp(
        voiceBackend: _FakeVoiceBackend(''),
        configOverride: whisperConfig(),
        floatingPlatform: platform,
        authService: auth,
        withQuickHost: true,
        withLockGate: true,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));

    expect(auth.calls, 1);
    expect(find.byType(LockScreen), findsNothing);
    expect(find.byKey(const ValueKey('quick-assistant-panel')), findsNothing);
  });

  testWidgets('reports screen fits narrow Arabic and English layouts', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final key = monthKey(now);
    await txns.put(
      Txn(
        id: 'report_expense',
        type: TxnType.expense,
        amountMinor: 123456700,
        dateKey: '$key-05',
        accountId: 'account_cash',
        spaceId: 'space_personal',
        categoryId: 'cat_dining',
        note: 'Big report test expense',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await txns.put(
      Txn(
        id: 'report_income',
        type: TxnType.income,
        amountMinor: 987654300,
        dateKey: '$key-03',
        accountId: 'account_bank',
        spaceId: 'space_business',
        categoryId: 'cat_sales',
        note: '',
        createdAt: now,
        updatedAt: now,
      ),
    );

    for (final locale in const <Locale>[Locale('en'), Locale('ar')]) {
      await tester.pumpWidget(
        buildApp(
          voiceBackend: _FakeVoiceBackend(''),
          locale: locale,
          home: const ReportsScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    }
  });
}
