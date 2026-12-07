import 'dart:convert';

import '../models/enums.dart';
import '../utils/date_utils.dart';
import '../utils/money.dart';
import 'ai_models.dart';
import 'bilingual_parser.dart';
import 'built_in_nlu_engine.dart';
import 'local_ai_engine.dart';

/// Interface for an on-device LLM runtime (e.g. local GGUF / MediaPipe / ONNX
/// GenAI model loaded from local device storage, with zero network access).
abstract class LocalLlmRuntime {
  bool get isReady;
  String? get loadedModelPath;

  Future<String?> completeJson({
    required String systemPrompt,
    required String userInput,
  });
}

/// Default no-op local LLM runtime when no external `.gguf`/`.tflite` runtime
/// is attached yet.
class UnconfiguredLocalLlmRuntime implements LocalLlmRuntime {
  const UnconfiguredLocalLlmRuntime({this.modelPath});

  final String? modelPath;

  @override
  bool get isReady => false;

  @override
  String? get loadedModelPath => modelPath;

  @override
  Future<String?> completeJson({
    required String systemPrompt,
    required String userInput,
  }) async {
    return null;
  }
}

/// Builds constrained local prompts and validates JSON outputs from an on-device
/// LLM into typed [AiParsedCommand] values without ever risking hallucinated
/// math or direct database access.
abstract final class LocalLlmSchema {
  static String buildSystemPrompt(AiContext context) {
    final spaces = context.spaces
        .map((s) => '${s.id}:${s.nameEn}/${s.nameAr}(${s.kind.code})')
        .join(', ');
    final accounts = context.accounts
        .map((a) => '${a.id}:${a.nameEn}/${a.nameAr}(${a.type.code})')
        .join(', ');
    final categories = context.categories
        .map((c) => '${c.id}:${c.nameEn}/${c.nameAr}(${c.kind.code})')
        .join(', ');

    return '''
You are Rofin's offline financial command translator. Output ONLY valid JSON.
Today: ${dateKey(context.now)}, Currency: ${context.currencyCode}, ActiveSpace: ${context.activeSpaceId}.
Spaces: [$spaces]
Accounts: [$accounts]
Categories: [$categories]
Schema:
{"intent":"add|remove|aggregate|report|help","type":"expense|income|transfer|null","amount":number|null,"spaceId":"string|null","accountId":"string|null","toAccountId":"string|null","categoryId":"string|null","dateKey":"YYYY-MM-DD|null","note":"string","metric":"sum|count|average|max|min|net|balance|compare|list|null","groupBy":"none|category|space|account|month|day","startDateKey":"YYYY-MM-DD|null","endDateKey":"YYYY-MM-DD|null","latestOnly":boolean}
''';
  }

  static AiParsedCommand? parseJsonResponse({
    required String jsonText,
    required String rawInput,
    required AiContext context,
    required String engineSource,
  }) {
    try {
      final cleaned = jsonText
          .trim()
          .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
          .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
          .replaceAll(RegExp(r'```\s*$', multiLine: true), '')
          .trim();
      final decoded = jsonDecode(cleaned);
      if (decoded is! Map) {
        return null;
      }
      final map = Map<String, dynamic>.from(decoded);
      final intent = (map['intent'] ?? '').toString().toLowerCase();

      final validSpaceIds = context.spaces.map((s) => s.id).toSet();
      final validAccountIds = context.accounts.map((a) => a.id).toSet();
      final validCategoryIds = context.categories.map((c) => c.id).toSet();

      String? safeSpaceId(Object? v) {
        final s = v?.toString();
        if (s == 'all') return 'all';
        return s != null && validSpaceIds.contains(s) ? s : null;
      }

      String? safeAccountId(Object? v) {
        final s = v?.toString();
        return s != null && validAccountIds.contains(s) ? s : null;
      }

      String? safeCategoryId(Object? v) {
        final s = v?.toString();
        return s != null && validCategoryIds.contains(s) ? s : null;
      }

      TxnType? safeType(Object? v) {
        return switch (v?.toString()) {
          'income' => TxnType.income,
          'expense' => TxnType.expense,
          'transfer' => TxnType.transfer,
          _ => null,
        };
      }

      final amountRaw = map['amount'];
      int? amountMinor;
      if (amountRaw is num && amountRaw > 0) {
        amountMinor = parseMoneyToMinor(amountRaw.toString(), context.currencyCode);
      } else if (amountRaw is String) {
        amountMinor = parseMoneyToMinor(amountRaw, context.currencyCode);
      }

      final startKey = map['startDateKey']?.toString();
      final endKey = map['endDateKey']?.toString();
      final dateRange = (startKey != null && startKey.isNotEmpty) ||
              (endKey != null && endKey.isNotEmpty)
          ? AiDateRange(
              startDateKey: startKey?.isNotEmpty == true ? startKey : null,
              endDateKey: endKey?.isNotEmpty == true ? endKey : null,
              labelEn: '${startKey ?? '...'} → ${endKey ?? '...'}',
              labelAr: '${startKey ?? '...'} ← ${endKey ?? '...'}',
            )
          : null;

      switch (intent) {
        case 'add':
          final fallbackSpace = context.activeSpaceId == 'all'
              ? (context.spaces.isNotEmpty ? context.spaces.first.id : 'space_personal')
              : context.activeSpaceId;
          final fallbackAccount =
              context.accounts.isNotEmpty ? context.accounts.first.id : null;
          return AiAddCommand(
            draft: AiTransactionDraft(
              type: safeType(map['type']) ?? TxnType.expense,
              amountMinor: amountMinor,
              spaceId: safeSpaceId(map['spaceId']) ?? fallbackSpace,
              accountId: safeAccountId(map['accountId']) ?? fallbackAccount,
              toAccountId: safeAccountId(map['toAccountId']),
              categoryId: safeCategoryId(map['categoryId']),
              dateKey: (map['dateKey']?.toString().isNotEmpty ?? false)
                  ? map['dateKey'].toString()
                  : dateKey(context.now),
              note: (map['note'] ?? '').toString().trim(),
              confidence: 0.85,
            ),
            rawInput: rawInput,
            engineSource: engineSource,
          );
        case 'remove':
          return AiRemoveCommand(
            filter: AiTransactionFilter(
              type: safeType(map['type']),
              spaceId: safeSpaceId(map['spaceId']),
              accountId: safeAccountId(map['accountId']),
              categoryId: safeCategoryId(map['categoryId']),
              dateRange: dateRange,
              exactAmountMinor: amountMinor,
              noteQuery: (map['note'] ?? '').toString().trim().isEmpty
                  ? null
                  : (map['note'] ?? '').toString().trim(),
              latestOnly: map['latestOnly'] == true,
            ),
            rawInput: rawInput,
            engineSource: engineSource,
          );
        case 'aggregate':
          final metric = switch (map['metric']?.toString()) {
            'count' => AiAggregateMetric.count,
            'average' => AiAggregateMetric.average,
            'max' => AiAggregateMetric.max,
            'min' => AiAggregateMetric.min,
            'net' => AiAggregateMetric.net,
            'balance' => AiAggregateMetric.balance,
            'compare' => AiAggregateMetric.compare,
            'list' => AiAggregateMetric.list,
            _ => AiAggregateMetric.sum,
          };
          final groupBy = switch (map['groupBy']?.toString()) {
            'category' => AiGroupBy.category,
            'space' => AiGroupBy.space,
            'account' => AiGroupBy.account,
            'month' => AiGroupBy.month,
            'day' => AiGroupBy.day,
            _ => AiGroupBy.none,
          };
          return AiAggregateCommand(
            metric: metric,
            groupBy: groupBy,
            filter: AiTransactionFilter(
              type: safeType(map['type']),
              spaceId: safeSpaceId(map['spaceId']) ?? context.activeSpaceId,
              accountId: safeAccountId(map['accountId']),
              categoryId: safeCategoryId(map['categoryId']),
              dateRange:
                  dateRange ?? BilingualParser.defaultMonthRange(context.now),
              noteQuery: (map['note'] ?? '').toString().trim().isEmpty
                  ? null
                  : (map['note'] ?? '').toString().trim(),
            ),
            rawInput: rawInput,
            engineSource: engineSource,
          );
        case 'report':
          return AiReportCommand(
            spaceId: safeSpaceId(map['spaceId']) ?? context.activeSpaceId,
            dateRange:
                dateRange ?? BilingualParser.defaultMonthRange(context.now),
            rawInput: rawInput,
            engineSource: engineSource,
          );
        case 'help':
          return AiHelpCommand(rawInput: rawInput, engineSource: engineSource);
        default:
          return null;
      }
    } catch (_) {
      return null;
    }
  }
}

/// Hybrid Local AI Engine:
/// 1. Runs the instant, deterministic [BuiltInFinancialNluEngine] first.
/// 2. If [mode] is [AiEngineMode.hybridLocalLlm] and an on-device
///    [LocalLlmRuntime] is loaded and ready, delegates low-confidence or
///    unknown utterances to the local LLM and validates its structured JSON.
class HybridLocalAiEngine implements LocalAiEngine {
  HybridLocalAiEngine({
    BuiltInFinancialNluEngine? nluEngine,
    LocalLlmRuntime? llmRuntime,
    this.mode = AiEngineMode.builtInNlu,
  })  : _nlu = nluEngine ?? const BuiltInFinancialNluEngine(),
        _llm = llmRuntime ?? const UnconfiguredLocalLlmRuntime();

  final BuiltInFinancialNluEngine _nlu;
  final LocalLlmRuntime _llm;
  final AiEngineMode mode;

  @override
  String get id => mode == AiEngineMode.hybridLocalLlm && _llm.isReady
      ? 'hybrid_local_llm'
      : _nlu.id;

  @override
  String get displayNameEn => mode == AiEngineMode.hybridLocalLlm && _llm.isReady
      ? 'Hybrid (NLU + Local LLM)'
      : _nlu.displayNameEn;

  @override
  String get displayNameAr => mode == AiEngineMode.hybridLocalLlm && _llm.isReady
      ? 'هجين (محرك مدمج + نموذج محلي)'
      : _nlu.displayNameAr;

  @override
  Future<AiParsedCommand> parse({
    required String input,
    required AiContext context,
  }) async {
    final nluResult = await _nlu.parse(input: input, context: context);

    final shouldEscalate = mode == AiEngineMode.hybridLocalLlm &&
        _llm.isReady &&
        (nluResult is AiUnknownCommand ||
            (nluResult is AiAddCommand && nluResult.draft.confidence < 0.7));

    if (!shouldEscalate) {
      return nluResult;
    }

    final jsonOutput = await _llm.completeJson(
      systemPrompt: LocalLlmSchema.buildSystemPrompt(context),
      userInput: input,
    );

    if (jsonOutput == null) {
      return nluResult;
    }

    final llmParsed = LocalLlmSchema.parseJsonResponse(
      jsonText: jsonOutput,
      rawInput: input,
      context: context,
      engineSource: 'local_llm',
    );

    return llmParsed ?? nluResult;
  }
}
