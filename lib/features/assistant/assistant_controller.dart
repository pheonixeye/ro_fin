import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/ai/ai_models.dart';
import '../../core/ai/assistant_settings.dart';
import '../../core/ai/built_in_nlu_engine.dart';
import '../../core/ai/financial_query_executor.dart';
import '../../core/ai/local_ai_engine.dart';
import '../../core/ai/llm/fllama_local_llm_runtime.dart';
import '../../core/ai/llm/llm_capability.dart';
import '../../core/ai/llm/local_llm_manager.dart';
import '../../core/ai/llm/runtime_platform.dart';
import '../../core/ai/local_llm_adapter.dart';
import '../../core/ai/local_model_manager.dart';
import '../../core/ai/offline_voice_service.dart';
import '../../core/models/enums.dart';
import '../../core/models/txn.dart';
import '../../core/providers/app_providers.dart';

export '../../core/ai/llm/llm_capability.dart' show LocalLlmAvailability;

final assistantConfigRepositoryProvider = Provider<AssistantConfigRepository>((
  ref,
) {
  return AssistantConfigRepository(ref.watch(databaseProvider).settingsBox);
});

class AssistantConfigController extends Notifier<AssistantConfig> {
  @override
  AssistantConfig build() {
    final repo = ref.watch(assistantConfigRepositoryProvider);
    final loaded = repo.load();
    if (!loaded.hasConfiguredSttFiles) {
      Future<void>.microtask(_checkBundledAssets);
    }
    return loaded;
  }

  AssistantConfigRepository get _repo =>
      ref.read(assistantConfigRepositoryProvider);

  Future<void> _checkBundledAssets() async {
    final resolved = await LocalModelManager.resolveBundledAssets(state);
    if (resolved != null) {
      await _save(resolved);
    }
  }

  Future<void> _save(AssistantConfig next) async {
    state = next;
    await _repo.save(next);
  }

  Future<void> setEngineMode(AiEngineMode mode) =>
      _save(state.copyWith(engineMode: mode));

  Future<void> setSttModelType(OfflineSttModelType type) =>
      _save(state.copyWith(sttModelType: type));

  Future<void> setSttLanguage(String language) =>
      _save(state.copyWith(sttLanguage: language));

  Future<void> setFloatingAssistantEnabled(bool enabled) =>
      _save(state.copyWith(floatingAssistantEnabled: enabled));

  Future<bool> importSttDirectory(String dirPath) async {
    final updated = await LocalModelManager.importSttDirectory(
      sourceDirectoryPath: dirPath,
      current: state,
    );
    if (updated == null) {
      return false;
    }
    await _save(updated);
    return true;
  }

  Future<void> importWhisperFiles({
    required String encoderPath,
    required String decoderPath,
    required String tokensPath,
  }) async {
    final updated = await LocalModelManager.importWhisperFiles(
      encoderSourcePath: encoderPath,
      decoderSourcePath: decoderPath,
      tokensSourcePath: tokensPath,
      current: state,
    );
    await _save(updated);
  }

  Future<void> importSingleModelFiles({
    required OfflineSttModelType modelType,
    required String modelPath,
    required String tokensPath,
  }) async {
    final updated = await LocalModelManager.importSingleModelFiles(
      modelType: modelType,
      modelSourcePath: modelPath,
      tokensSourcePath: tokensPath,
      current: state,
    );
    await _save(updated);
  }

  Future<void> importTinyAsrFile(String filePath) async {
    final updated = await LocalModelManager.importTinyAsrFile(
      modelSourcePath: filePath,
      current: state,
    );
    await _save(updated);
  }

  Future<void> importLocalLlmFile(String filePath) async {
    final updated = await LocalModelManager.importLocalLlmFile(
      sourcePath: filePath,
      current: state,
    );
    await _save(updated);
  }

  Future<void> clearSttModels() async {
    await LocalModelManager.clearSttDirectory();
    await _save(
      state.copyWith(
        sttEncoderPath: '',
        sttDecoderPath: '',
        sttSingleModelPath: '',
        sttTokensPath: '',
        sttVadPath: '',
      ),
    );
  }

  Future<void> clearLlmModel() async {
    await LocalModelManager.clearLlmDirectory();
    await _save(
      state.copyWith(
        engineMode: AiEngineMode.builtInNlu,
        localLlmModelPath: '',
      ),
    );
  }
}

final assistantConfigProvider =
    NotifierProvider<AssistantConfigController, AssistantConfig>(
      AssistantConfigController.new,
    );

final voiceSttBackendProvider = Provider<VoiceSttBackend>((ref) {
  final backend = SherpaOnnxVoiceBackend();
  ref.onDispose(backend.dispose);
  return backend;
});

class LlmDiagnosticsController extends Notifier<LlmRuntimeMetrics?> {
  static const String metricsKey = 'assistant_llm_metrics';

  @override
  LlmRuntimeMetrics? build() {
    try {
      final raw = ref.read(databaseProvider).settingsBox.get(metricsKey);
      if (raw is Map) {
        return LlmRuntimeMetrics.fromMap(Map<String, dynamic>.from(raw));
      }
    } catch (_) {
      // Tests and startup recovery can run without a persisted box.
    }
    return null;
  }

  void record(LlmRuntimeMetrics metrics) {
    state = metrics;
    try {
      final box = ref.read(databaseProvider).settingsBox;
      unawaited(
        box.put(metricsKey, metrics.toMap()).then((_) {}, onError: (_) {}),
      );
    } catch (_) {
      // Persistence is diagnostic-only; an unavailable box must not fail a query.
    }
  }

  void clear() {
    state = null;
    try {
      final box = ref.read(databaseProvider).settingsBox;
      unawaited(box.delete(metricsKey).then((_) {}, onError: (_) {}));
    } catch (_) {}
  }
}

final llmDiagnosticsProvider =
    NotifierProvider<LlmDiagnosticsController, LlmRuntimeMetrics?>(
      LlmDiagnosticsController.new,
    );

final localLlmCapabilityProvider = Provider<LlmCapabilityInfo>((ref) {
  final config = ref.watch(assistantConfigProvider);
  final path = config.localLlmModelPath;
  final exists = path.isNotEmpty && modelFileExists(path);
  final bytes = exists ? modelFileSizeBytes(path) : null;
  final valid = path.isNotEmpty && isValidGgufModelFile(path);
  return evaluateLocalLlmCapability(
    runtimeEnabledByBuild: kEnableFllamaRuntime,
    nativeRuntimeSupported: isNativeLlmRuntimeSupported,
    modelPath: path,
    modelFileExists: exists,
    validGgufFile: valid,
    modelFileBytes: bytes,
    availableMemoryBytes: availableSystemMemoryBytes(),
    totalMemoryBytes: totalSystemMemoryBytes(),
    hostAbiSupported: isSupportedHostAbi,
    abiName: hostAbiName,
    freeStorageBytes: exists ? freeStorageBytes(path) : null,
  );
});

final localLlmAvailabilityProvider = Provider<LocalLlmAvailability>(
  (ref) => ref.watch(localLlmCapabilityProvider).status,
);

final localLlmManagerProvider = Provider<LocalLlmManager>((ref) {
  final manager = LocalLlmManager();
  ref.onDispose(manager.dispose);
  return manager;
});

final localLlmRuntimeProvider = Provider<LocalLlmRuntime>((ref) {
  final config = ref.watch(assistantConfigProvider);
  final capability = ref.watch(localLlmCapabilityProvider);
  final manager = ref.watch(localLlmManagerProvider);

  if (capability.status == LocalLlmAvailability.ready) {
    manager.configure(
      modelPath: config.localLlmModelPath,
      onMetrics: (metrics) {
        ref.read(llmDiagnosticsProvider.notifier).record(metrics);
      },
    );
    return manager;
  }
  manager.configure(modelPath: '', onMetrics: null);
  return UnconfiguredLocalLlmRuntime(modelPath: config.localLlmModelPath);
});

final localAiEngineProvider = Provider<LocalAiEngine>((ref) {
  final config = ref.watch(assistantConfigProvider);
  final llmRuntime = ref.watch(localLlmRuntimeProvider);
  return HybridLocalAiEngine(
    nluEngine: const BuiltInFinancialNluEngine(),
    llmRuntime: llmRuntime,
    mode: config.engineMode,
  );
});

enum AssistantVoicePhase { idle, listening, transcribing }

enum AssistantMutationStatus { pending, committed, cancelled }

class AssistantMessage {
  const AssistantMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.result,
    this.mutationStatus = AssistantMutationStatus.pending,
    this.savedTxn,
    this.deletedTxns = const <Txn>[],
    this.editableDraft,
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final AiExecutionResult? result;
  final AssistantMutationStatus mutationStatus;
  final Txn? savedTxn;
  final List<Txn> deletedTxns;
  final AiTransactionDraft? editableDraft;

  AssistantMessage copyWith({
    String? text,
    AiExecutionResult? result,
    AssistantMutationStatus? mutationStatus,
    Txn? savedTxn,
    bool clearSavedTxn = false,
    List<Txn>? deletedTxns,
    AiTransactionDraft? editableDraft,
  }) {
    return AssistantMessage(
      id: id,
      isUser: isUser,
      text: text ?? this.text,
      timestamp: timestamp,
      result: result ?? this.result,
      mutationStatus: mutationStatus ?? this.mutationStatus,
      savedTxn: clearSavedTxn ? null : (savedTxn ?? this.savedTxn),
      deletedTxns: deletedTxns ?? this.deletedTxns,
      editableDraft: editableDraft ?? this.editableDraft,
    );
  }
}

class AssistantErrorEvent {
  const AssistantErrorEvent({required this.code, this.details});

  final VoiceSttErrorCode code;
  final String? details;
}

class AssistantState {
  const AssistantState({
    this.messages = const <AssistantMessage>[],
    this.voicePhase = AssistantVoicePhase.idle,
    this.amplitude = 0.0,
    this.processingCommand = false,
    this.lastError,
  });

  final List<AssistantMessage> messages;
  final AssistantVoicePhase voicePhase;
  final double amplitude;
  final bool processingCommand;
  final AssistantErrorEvent? lastError;

  bool get isListening => voicePhase == AssistantVoicePhase.listening;
  bool get isTranscribing => voicePhase == AssistantVoicePhase.transcribing;

  AssistantState copyWith({
    List<AssistantMessage>? messages,
    AssistantVoicePhase? voicePhase,
    double? amplitude,
    bool? processingCommand,
    AssistantErrorEvent? lastError,
    bool clearError = false,
  }) {
    return AssistantState(
      messages: messages ?? this.messages,
      voicePhase: voicePhase ?? this.voicePhase,
      amplitude: amplitude ?? this.amplitude,
      processingCommand: processingCommand ?? this.processingCommand,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

class AssistantController extends Notifier<AssistantState> {
  static const Uuid _uuid = Uuid();
  StreamSubscription<double>? _ampSub;

  @override
  AssistantState build() {
    ref.onDispose(() {
      _ampSub?.cancel();
    });
    return const AssistantState();
  }

  void clearError() {
    if (state.lastError != null) {
      state = state.copyWith(clearError: true);
    }
  }

  void clearConversation() {
    state = state.copyWith(
      messages: const <AssistantMessage>[],
      clearError: true,
    );
  }

  Future<void> submitCommand(String rawText) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty || state.processingCommand) {
      return;
    }

    final userMessage = AssistantMessage(
      id: _uuid.v4(),
      isUser: true,
      text: trimmed,
      timestamp: DateTime.now(),
    );

    state = state.copyWith(
      messages: <AssistantMessage>[...state.messages, userMessage],
      processingCommand: true,
      clearError: true,
    );

    try {
      final settings = ref.read(settingsProvider);
      final spaces =
          (ref.read(spacesProvider).value ??
                  ref.read(spacesRepositoryProvider).getAll())
              .where((s) => !s.archived)
              .toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      final accounts =
          (ref.read(accountsProvider).value ??
                  ref.read(accountsRepositoryProvider).getAll())
              .where((a) => !a.archived)
              .toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      final categories =
          (ref.read(categoriesProvider).value ??
                  ref.read(categoriesRepositoryProvider).getAll())
              .where((c) => !c.archived)
              .toList()
            ..sort((a, b) {
              final byKind = a.kind.index.compareTo(b.kind.index);
              return byKind != 0 ? byKind : a.sortOrder.compareTo(b.sortOrder);
            });
      final transactions =
          ref.read(transactionsProvider).value ??
          ref.read(transactionsRepositoryProvider).getAll();
      final budgets =
          ref.read(budgetsProvider).value ??
          ref.read(budgetsRepositoryProvider).getAll();
      final now = DateTime.now();

      final aiContext = AiContext(
        spaces: spaces,
        accounts: accounts,
        categories: categories,
        activeSpaceId: settings.activeSpaceId,
        currencyCode: settings.currencyCode,
        locale: settings.locale,
        now: now,
      );

      final engine = ref.read(localAiEngineProvider);
      final command = await engine.parse(input: trimmed, context: aiContext);

      final result = FinancialQueryExecutor.execute(
        command: command,
        transactions: transactions,
        accounts: accounts,
        categories: categories,
        spaces: spaces,
        budgets: budgets,
        currencyCode: settings.currencyCode,
        now: now,
      );

      final payload = result.payload;
      final assistantMessage = AssistantMessage(
        id: _uuid.v4(),
        isUser: false,
        text: result.localizedMessage(settings.locale),
        timestamp: DateTime.now(),
        result: result,
        editableDraft: payload is AiPendingAddPayload ? payload.draft : null,
      );

      state = state.copyWith(
        messages: <AssistantMessage>[...state.messages, assistantMessage],
        processingCommand: false,
      );
    } catch (_) {
      state = state.copyWith(processingCommand: false);
    }
  }

  Future<void> toggleVoiceCapture() async {
    if (state.isTranscribing) {
      return;
    }
    if (state.isListening) {
      await stopAndProcessVoice();
    } else {
      await startVoiceCapture();
    }
  }

  Future<void> startVoiceCapture() async {
    if (state.voicePhase != AssistantVoicePhase.idle) {
      return;
    }

    final config = ref.read(assistantConfigProvider);
    if (!config.hasConfiguredSttFiles) {
      state = state.copyWith(
        lastError: const AssistantErrorEvent(
          code: VoiceSttErrorCode.modelNotConfigured,
        ),
      );
      return;
    }

    final backend = ref.read(voiceSttBackendProvider);
    try {
      _detachAmplitude();
      _ampSub = backend.amplitudeStream.listen((level) {
        if (state.isListening) {
          state = state.copyWith(amplitude: level);
        }
      });

      await backend.startRecording();
      state = state.copyWith(
        voicePhase: AssistantVoicePhase.listening,
        amplitude: 0.1,
        clearError: true,
      );
    } on VoiceSttException catch (error) {
      _detachAmplitude();
      state = state.copyWith(
        voicePhase: AssistantVoicePhase.idle,
        amplitude: 0.0,
        lastError: AssistantErrorEvent(
          code: error.code,
          details: error.details,
        ),
      );
    } catch (error) {
      _detachAmplitude();
      state = state.copyWith(
        voicePhase: AssistantVoicePhase.idle,
        amplitude: 0.0,
        lastError: AssistantErrorEvent(
          code: VoiceSttErrorCode.transcriptionFailed,
          details: error.toString(),
        ),
      );
    }
  }

  Future<void> stopAndProcessVoice() async {
    if (!state.isListening) {
      return;
    }

    state = state.copyWith(
      voicePhase: AssistantVoicePhase.transcribing,
      amplitude: 0.0,
    );

    final backend = ref.read(voiceSttBackendProvider);
    final config = ref.read(assistantConfigProvider);

    try {
      final result = await backend.stopAndTranscribe(config);
      _detachAmplitude();
      state = state.copyWith(voicePhase: AssistantVoicePhase.idle);

      if (result.text.trim().isEmpty) {
        state = state.copyWith(
          lastError: const AssistantErrorEvent(
            code: VoiceSttErrorCode.transcriptionFailed,
            details: 'empty',
          ),
        );
        return;
      }

      await submitCommand(result.text);
    } on VoiceSttException catch (error) {
      _detachAmplitude();
      state = state.copyWith(
        voicePhase: AssistantVoicePhase.idle,
        amplitude: 0.0,
        lastError: AssistantErrorEvent(
          code: error.code,
          details: error.details,
        ),
      );
    } catch (error) {
      _detachAmplitude();
      state = state.copyWith(
        voicePhase: AssistantVoicePhase.idle,
        amplitude: 0.0,
        lastError: AssistantErrorEvent(
          code: VoiceSttErrorCode.transcriptionFailed,
          details: error.toString(),
        ),
      );
    }
  }

  Future<void> cancelVoiceCapture() async {
    _detachAmplitude();
    await ref.read(voiceSttBackendProvider).cancelRecording();
    state = state.copyWith(
      voicePhase: AssistantVoicePhase.idle,
      amplitude: 0.0,
    );
  }

  void _detachAmplitude() {
    final sub = _ampSub;
    _ampSub = null;
    unawaited(sub?.cancel());
  }

  void updatePendingAddDraft(String messageId, AiTransactionDraft nextDraft) {
    _replaceMessage(messageId, (msg) => msg.copyWith(editableDraft: nextDraft));
  }

  Future<bool> confirmPendingAdd(String messageId) async {
    final msg = state.messages.where((m) => m.id == messageId).firstOrNull;
    final draft = msg?.editableDraft;
    if (msg == null || draft == null || !draft.isComplete) {
      return false;
    }

    final now = DateTime.now();
    final txn = Txn(
      id: _uuid.v4(),
      type: draft.type,
      amountMinor: draft.amountMinor!,
      dateKey: draft.dateKey,
      accountId: draft.accountId!,
      spaceId: draft.spaceId!,
      categoryId: draft.type == TxnType.transfer ? null : draft.categoryId,
      toAccountId: draft.type == TxnType.transfer ? draft.toAccountId : null,
      note: draft.note.trim(),
      createdAt: now,
      updatedAt: now,
    );

    await ref.read(transactionsRepositoryProvider).put(txn);

    _replaceMessage(
      messageId,
      (current) => current.copyWith(
        mutationStatus: AssistantMutationStatus.committed,
        savedTxn: txn,
      ),
    );
    return true;
  }

  Future<void> undoSavedAdd(String messageId) async {
    final msg = state.messages.where((m) => m.id == messageId).firstOrNull;
    final saved = msg?.savedTxn;
    if (msg == null || saved == null) {
      return;
    }
    await ref.read(transactionsRepositoryProvider).delete(saved.id);
    _replaceMessage(
      messageId,
      (current) => current.copyWith(
        mutationStatus: AssistantMutationStatus.pending,
        clearSavedTxn: true,
      ),
    );
  }

  void cancelPendingMutation(String messageId) {
    _replaceMessage(
      messageId,
      (current) =>
          current.copyWith(mutationStatus: AssistantMutationStatus.cancelled),
    );
  }

  Future<int> confirmPendingRemove(
    String messageId,
    List<String> selectedIds,
  ) async {
    final msg = state.messages.where((m) => m.id == messageId).firstOrNull;
    final payload = msg?.result?.payload;
    if (msg == null || payload is! AiPendingRemovePayload) {
      return 0;
    }

    final repo = ref.read(transactionsRepositoryProvider);
    final toDelete = payload.matches
        .where((txn) => selectedIds.contains(txn.id))
        .toList(growable: false);

    if (toDelete.isEmpty) {
      return 0;
    }

    for (final txn in toDelete) {
      await repo.delete(txn.id);
    }

    _replaceMessage(
      messageId,
      (current) => current.copyWith(
        mutationStatus: AssistantMutationStatus.committed,
        deletedTxns: toDelete,
      ),
    );
    return toDelete.length;
  }

  Future<void> undoDeletedTransactions(String messageId) async {
    final msg = state.messages.where((m) => m.id == messageId).firstOrNull;
    if (msg == null || msg.deletedTxns.isEmpty) {
      return;
    }

    await ref.read(transactionsRepositoryProvider).putAll(msg.deletedTxns);
    _replaceMessage(
      messageId,
      (current) => current.copyWith(
        mutationStatus: AssistantMutationStatus.pending,
        deletedTxns: const <Txn>[],
      ),
    );
  }

  void _replaceMessage(
    String messageId,
    AssistantMessage Function(AssistantMessage current) transform,
  ) {
    state = state.copyWith(
      messages: state.messages
          .map((m) => m.id == messageId ? transform(m) : m)
          .toList(growable: false),
    );
  }
}

final assistantProvider = NotifierProvider<AssistantController, AssistantState>(
  AssistantController.new,
);
