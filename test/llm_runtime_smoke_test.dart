import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/llm/fllama_local_llm_runtime.dart';
import 'package:rofin/core/ai/local_llm_adapter.dart';
import 'package:rofin/core/database/seed_service.dart';
import 'package:rofin/core/models/enums.dart';
import 'package:rofin/core/utils/date_utils.dart';

/// Desktop/VM smoke test for the Phase 1 runtime.
///
/// It is skipped unless a model path is supplied:
///
/// ```sh
/// LD_LIBRARY_PATH=build/native_assets/linux \
/// fvm flutter test test/llm_runtime_smoke_test.dart \
///   --dart-define=ROFIN_LLM_MODEL_PATH=/path/to/model.gguf
/// ```
///
/// The `LD_LIBRARY_PATH` entry is only needed for `flutter test` on desktop;
/// Android loads the native asset from the app bundle.
void main() {
  const modelPath = String.fromEnvironment('ROFIN_LLM_MODEL_PATH');

  test('local LLM runtime returns schema-valid commands', () async {
    if (modelPath.isEmpty) {
      markTestSkipped(
        'Set --dart-define=ROFIN_LLM_MODEL_PATH=/path/to/model.gguf',
      );
      return;
    }

    final context = AiContext(
      spaces: SeedService.defaultSpaces(),
      accounts: SeedService.defaultAccounts('EGP'),
      categories: SeedService.defaultCategories(),
      activeSpaceId: 'space_personal',
      currencyCode: 'EGP',
      locale: 'ar',
      now: DateTime.now(),
    );
    final now = context.now;
    final today = dateKey(now);
    final lastMonthStart = dateKey(DateTime(now.year, now.month - 1, 1));
    final lastMonthEnd = dateKey(DateTime(now.year, now.month, 0));
    final thisMonthStart = dateKey(DateTime(now.year, now.month, 1));
    final thisMonthEnd = dateKey(DateTime(now.year, now.month + 1, 0));

    final runtime = FllamaLocalLlmRuntime(
      modelPath: modelPath,
      onMetrics: (metrics) {
        debugPrint('[spike] $metrics');
        if (metrics.promptTokens != null) {
          // Leave at least maxTokens of headroom in the 1024-token context.
          expect(metrics.promptTokens, lessThanOrEqualTo(832));
        }
      },
    );
    addTearDown(runtime.dispose);

    const cases = <({String input, String kind})>[
      (input: 'أضف 250 جنيه غداء اليوم', kind: 'expense_ar'),
      (input: 'spent 80 EGP on coffee today', kind: 'expense_en'),
      (input: 'received 5000 salary today', kind: 'income_en'),
      (input: 'transfer 300 from cash to bank', kind: 'transfer_en'),
      (input: 'how much did I spend last month?', kind: 'query_en'),
      (input: 'تقرير الشهر ده', kind: 'report_ar'),
    ];

    for (var index = 0; index < cases.length; index++) {
      final testCase = cases[index];
      final input = testCase.input;
      final raw = await runtime.completeJson(
        systemPrompt: LocalLlmSchema.buildSystemPrompt(
          context,
          userInput: input,
        ),
        userInput: input,
      );

      expect(raw, isNotNull, reason: 'No response for: $input');
      expect(jsonDecode(raw!), isA<Map<String, dynamic>>());
      debugPrint('[spike] ${testCase.kind} raw: $raw');

      final parsed = LocalLlmSchema.parseJsonResponse(
        jsonText: raw,
        rawInput: input,
        context: context,
        engineSource: 'local_llm',
      );

      switch (testCase.kind) {
        case 'expense_ar':
          final draft = _addDraft(parsed, input);
          expect(draft.type, TxnType.expense);
          expect(draft.amountMinor, 25000);
          expect(draft.categoryId, 'cat_dining');
          expect(draft.note, contains('غداء'));
          _expectGroundedAdd(draft, today);
        case 'expense_en':
          final draft = _addDraft(parsed, input);
          expect(draft.type, TxnType.expense);
          expect(draft.amountMinor, 8000);
          expect(draft.categoryId, 'cat_dining');
          expect(draft.note.toLowerCase(), contains('coffee'));
          _expectGroundedAdd(draft, today);
        case 'income_en':
          final draft = _addDraft(parsed, input);
          expect(draft.type, TxnType.income);
          expect(draft.amountMinor, 500000);
          expect(draft.categoryId, 'cat_salary');
          expect(draft.note.toLowerCase(), contains('salary'));
          _expectGroundedAdd(draft, today);
        case 'transfer_en':
          final draft = _addDraft(parsed, input);
          expect(draft.type, TxnType.transfer);
          expect(draft.amountMinor, 30000);
          expect(draft.accountId, 'account_cash');
          expect(draft.toAccountId, 'account_bank');
          expect(draft.categoryId, isNull);
          _expectGroundedAdd(draft, today);
        case 'query_en':
          expect(parsed, isA<AiAggregateCommand>(), reason: 'Raw: $raw');
          final command = parsed! as AiAggregateCommand;
          expect(command.metric, AiAggregateMetric.sum);
          expect(command.filter.type, TxnType.expense);
          expect(command.filter.dateRange?.startDateKey, lastMonthStart);
          expect(command.filter.dateRange?.endDateKey, lastMonthEnd);
        case 'report_ar':
          expect(parsed, isA<AiReportCommand>(), reason: 'Raw: $raw');
          final command = parsed! as AiReportCommand;
          expect(command.dateRange?.startDateKey, thisMonthStart);
          expect(command.dateRange?.endDateKey, thisMonthEnd);
        default:
          fail('Unknown case: ${testCase.kind}');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}

AiTransactionDraft _addDraft(AiParsedCommand? parsed, String input) {
  expect(parsed, isA<AiAddCommand>(), reason: 'Not an add for "$input"');
  return (parsed! as AiAddCommand).draft;
}

void _expectGroundedAdd(AiTransactionDraft draft, String today) {
  expect(draft.spaceId, 'space_personal');
  expect(draft.accountId, isNotNull);
  expect(draft.dateKey, today);
  expect(draft.note.toLowerCase(), isNot('string'));
}
