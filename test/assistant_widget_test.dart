import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/assistant_settings.dart';
import 'package:rofin/core/ai/offline_voice_service.dart';
import 'package:rofin/core/database/app_database.dart';
import 'package:rofin/core/database/hive_list_repository.dart';
import 'package:rofin/core/database/seed_service.dart';
import 'package:rofin/core/models/app_settings.dart';
import 'package:rofin/core/models/txn.dart';
import 'package:rofin/core/providers/app_providers.dart';
import 'package:rofin/core/services/external_link_service.dart';
import 'package:rofin/features/assistant/assistant_controller.dart';
import 'package:rofin/features/assistant/assistant_screen.dart';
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
      const AppSettings(locale: 'en', onboardingComplete: true).toMap(),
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
    ExternalLinkOpener? linkOpener,
  }) {
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        transactionsRepositoryProvider.overrideWithValue(txns),
        voiceSttBackendProvider.overrideWithValue(voiceBackend),
        if (linkOpener != null)
          externalLinkOpenerProvider.overrideWithValue(linkOpener),
        if (configOverride != null)
          assistantConfigProvider.overrideWith(
            () => _TestAssistantConfigController(configOverride),
          ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: const AssistantScreen(),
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
}
