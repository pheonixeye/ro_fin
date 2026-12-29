import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/bilingual_parser.dart';
import 'package:rofin/core/ai/built_in_nlu_engine.dart';
import 'package:rofin/core/ai/financial_query_executor.dart';
import 'package:rofin/core/ai/local_llm_adapter.dart';
import 'package:rofin/core/database/seed_service.dart';
import 'package:rofin/core/models/budget.dart';
import 'package:rofin/core/models/enums.dart';
import 'package:rofin/core/models/txn.dart';

Txn _txn({
  required String id,
  required TxnType type,
  required int amountMinor,
  required String dateKey,
  String? categoryId,
  String spaceId = 'space_personal',
  String note = '',
}) {
  final when = DateTime(2026, 12, 30, 10);
  return Txn(
    id: id,
    type: type,
    amountMinor: amountMinor,
    dateKey: dateKey,
    accountId: 'account_cash',
    spaceId: spaceId,
    categoryId: categoryId,
    note: note,
    createdAt: when,
    updatedAt: when,
  );
}

class _FakeLlmRuntime implements LocalLlmRuntime {
  _FakeLlmRuntime(this.response);

  String response;
  bool called = false;
  String? lastPrompt;

  @override
  bool get isReady => true;

  @override
  String? get loadedModelPath => 'fake.gguf';

  @override
  Future<String?> completeJson({
    required String systemPrompt,
    required String userInput,
  }) async {
    called = true;
    lastPrompt = systemPrompt;
    return response;
  }

  @override
  void dispose() {}
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('ar');
  });

  final spaces = SeedService.defaultSpaces();
  final accounts = SeedService.defaultAccounts('EGP');
  final categories = SeedService.defaultCategories();
  final now = DateTime(2026, 12, 30, 12);
  final context = AiContext(
    spaces: spaces,
    accounts: accounts,
    categories: categories,
    activeSpaceId: 'all',
    currencyCode: 'EGP',
    locale: 'en',
    now: now,
  );
  const engine = BuiltInFinancialNluEngine();

  final txns = <Txn>[
    _txn(
      id: 'dec21',
      type: TxnType.expense,
      amountMinor: 15000,
      dateKey: '2026-12-21',
      categoryId: 'cat_groceries',
      note: 'groceries',
    ),
    _txn(
      id: 'dec23',
      type: TxnType.expense,
      amountMinor: 5000,
      dateKey: '2026-12-23',
      categoryId: 'cat_dining',
      note: 'coffee',
    ),
    _txn(
      id: 'dec28',
      type: TxnType.expense,
      amountMinor: 7000,
      dateKey: '2026-12-28',
      categoryId: 'cat_dining',
      note: 'coffee shop',
    ),
    _txn(
      id: 'dec26_income',
      type: TxnType.income,
      amountMinor: 50000,
      dateKey: '2026-12-26',
      categoryId: 'cat_salary',
      note: 'bonus',
    ),
    _txn(
      id: 'nov20',
      type: TxnType.expense,
      amountMinor: 9000,
      dateKey: '2026-11-20',
      categoryId: 'cat_groceries',
      note: 'old groceries',
    ),
  ];

  AiExecutionResult execute(AiParsedCommand command) {
    return FinancialQueryExecutor.execute(
      command: command,
      transactions: txns,
      accounts: accounts,
      categories: categories,
      spaces: spaces,
      budgets: const <Budget>[],
      currencyCode: 'EGP',
      now: now,
    );
  }

  group('period parsing improvements', () {
    test('week aliases resolve to the previous calendar week', () {
      for (final input in <String>[
        'report for last week',
        'past week report',
        'last week report',
        'تقرير آخر أسبوع',
        'تقرير الأسبوع الأخير',
        'تقرير الاسبوع السابق',
      ]) {
        final range = BilingualParser.extractDateRange(input, now)?.range;
        expect(range, isNotNull, reason: input);
        expect(range!.startDateKey, '2026-12-21', reason: input);
        expect(range.endDateKey, '2026-12-27', reason: input);
        expect(range.periodCode, 'last_week', reason: input);
      }
    });

    test(
      'weekly, monthly, quarterly and yearly aliases map to current period',
      () {
        final weekly = BilingualParser.extractDateRange(
          'weekly report',
          now,
        )?.range;
        expect(weekly?.startDateKey, '2026-12-28');
        expect(weekly?.endDateKey, '2026-12-30');
        expect(weekly?.periodCode, 'this_week');

        final monthly = BilingualParser.extractDateRange(
          'monthly report',
          now,
        )?.range;
        expect(monthly?.startDateKey, '2026-12-01');
        expect(monthly?.endDateKey, '2026-12-31');
        expect(monthly?.periodCode, 'this_month');

        final quarterly = BilingualParser.extractDateRange(
          'quarterly report',
          now,
        )?.range;
        expect(quarterly?.startDateKey, '2026-10-01');
        expect(quarterly?.endDateKey, '2026-12-31');
        expect(quarterly?.periodCode, 'this_quarter');

        final yearly = BilingualParser.extractDateRange(
          'annual report',
          now,
        )?.range;
        expect(yearly?.startDateKey, '2026-01-01');
        expect(yearly?.endDateKey, '2026-12-31');
        expect(yearly?.periodCode, 'this_year');
      },
    );

    test('canonical period codes resolve deterministically', () {
      final lastWeek = BilingualParser.extractCanonicalPeriod(
        'last_week',
        now,
      )?.range;
      expect(lastWeek?.startDateKey, '2026-12-21');
      expect(lastWeek?.endDateKey, '2026-12-27');
      expect(lastWeek?.periodCode, 'last_week');

      final last7 = BilingualParser.extractCanonicalPeriod(
        'last_7_days',
        now,
      )?.range;
      expect(last7?.startDateKey, '2026-12-24');
      expect(last7?.endDateKey, '2026-12-30');
    });

    test(
      'parser leaves missing periods unresolved and marks default fallback',
      () {
        final report = AiReportCommand(
          spaceId: 'all',
          dateRange: BilingualParser.defaultMonthRange(now),
          rawInput: 'report',
          engineSource: 'test',
        );
        expect(report.dateRange?.source, AiPeriodSource.defaultFallback);
        expect(BilingualParser.defaultMonthRange(now).periodCode, 'this_month');
      },
    );
  });

  group('hybrid deterministic priority', () {
    final monthReportJson =
        '{"intent":"report","type":null,"amount":null,"spaceId":"all","accountId":null,"toAccountId":null,"categoryId":null,"dateKey":null,"note":"","metric":null,"groupBy":"none","startDateKey":"2026-12-01","endDateKey":"2026-12-31","latestOnly":false}';

    test(
      'deterministic last-week period survives a wrong model month range',
      () async {
        final llm = _FakeLlmRuntime(monthReportJson);
        final hybrid = HybridLocalAiEngine(
          llmRuntime: llm,
          mode: AiEngineMode.hybridLocalLlm,
        );
        final cmd = await hybrid.parse(
          input: 'report for last week',
          context: context,
        );
        expect(llm.called, isTrue);
        expect(
          llm.lastPrompt,
          contains('Requested period: 2026-12-21..2026-12-27'),
        );
        expect(cmd, isA<AiReportCommand>());
        final report = cmd as AiReportCommand;
        expect(report.dateRange?.startDateKey, '2026-12-21');
        expect(report.dateRange?.endDateKey, '2026-12-27');
        expect(report.engineSource, 'local_llm');
      },
    );

    test(
      'model cannot switch a deterministic report into an aggregate',
      () async {
        final llm = _FakeLlmRuntime(
          '{"intent":"aggregate","type":"expense","amount":null,"spaceId":"all","accountId":null,"toAccountId":null,"categoryId":null,"dateKey":null,"note":"","metric":"sum","groupBy":"none","startDateKey":"2026-12-01","endDateKey":"2026-12-31","latestOnly":false}',
        );
        final hybrid = HybridLocalAiEngine(
          llmRuntime: llm,
          mode: AiEngineMode.hybridLocalLlm,
        );
        final cmd = await hybrid.parse(
          input: 'report for last week',
          context: context,
        );
        expect(cmd, isA<AiReportCommand>());
        final report = cmd as AiReportCommand;
        expect(report.dateRange?.startDateKey, '2026-12-21');
        expect(report.engineSource, 'built_in_nlu');
      },
    );

    test('weekly report prompt stays on the week, not a month', () async {
      final llm = _FakeLlmRuntime(monthReportJson);
      final hybrid = HybridLocalAiEngine(
        llmRuntime: llm,
        mode: AiEngineMode.hybridLocalLlm,
      );
      final cmd = await hybrid.parse(input: 'weekly report', context: context);
      expect(cmd, isA<AiReportCommand>());
      final report = cmd as AiReportCommand;
      expect(report.dateRange?.startDateKey, '2026-12-28');
      expect(report.dateRange?.endDateKey, '2026-12-30');
      expect(
        llm.lastPrompt,
        contains('Requested period: 2026-12-28..2026-12-30'),
      );
    });
  });

  group('granular reports', () {
    test(
      'last week report only includes last week and shows explicit dates',
      () async {
        final cmd = await engine.parse(
          input: 'report for last week',
          context: context,
        );
        final report = (execute(cmd).payload as AiReportPayload).report;
        expect(report.periodLabelEn, 'Last week');
        expect(report.periodStartDateKey, '2026-12-21');
        expect(report.periodEndDateKey, '2026-12-27');
        expect(report.expenseMinor, 20000);
        expect(report.incomeMinor, 50000);
        expect(report.transactionCount, 3);
        expect(report.periodBreakdown, isEmpty);
      },
    );

    test('report by day returns zero-filled daily buckets', () async {
      final cmd = await engine.parse(
        input: 'report for last week by day',
        context: context,
      );
      final report = (execute(cmd).payload as AiReportPayload).report;
      expect(report.groupBy, AiGroupBy.day);
      expect(report.periodBreakdown.length, 7);
      expect(report.periodBreakdown.first.bucketKey, '2026-12-21');
      expect(report.periodBreakdown.first.expenseMinor, 15000);
      expect(report.periodBreakdown.first.incomeMinor, 0);
      // Dec 22 has no transaction but is still shown.
      expect(report.periodBreakdown[1].bucketKey, '2026-12-22');
      expect(report.periodBreakdown[1].count, 0);
      final dec23 = report.periodBreakdown[2];
      expect(dec23.bucketKey, '2026-12-23');
      expect(dec23.expenseMinor, 5000);
      final dec26 = report.periodBreakdown[5];
      expect(dec26.bucketKey, '2026-12-26');
      expect(dec26.incomeMinor, 50000);
    });

    test(
      'report by week groups period transactions into weekly buckets',
      () async {
        final cmd = await engine.parse(
          input: 'report for last 2 weeks by week',
          context: context,
        );
        final report = (execute(cmd).payload as AiReportPayload).report;
        expect(report.groupBy, AiGroupBy.week);
        expect(report.periodBreakdown, isNotEmpty);
        expect(
          report.periodBreakdown.fold<int>(0, (sum, b) => sum + b.expenseMinor),
          27000,
        );
        expect(
          report.periodBreakdown.fold<int>(0, (sum, b) => sum + b.incomeMinor),
          50000,
        );
      },
    );

    test(
      'deterministic parser extracts amount bounds on queries and reports',
      () async {
        final query = await engine.parse(
          input: 'expenses over 100 last week',
          context: context,
        );
        expect(query, isA<AiAggregateCommand>());
        final aggregate = query as AiAggregateCommand;
        expect(aggregate.filter.type, TxnType.expense);
        expect(aggregate.filter.minAmountMinor, 10000);
        expect(aggregate.filter.dateRange?.startDateKey, '2026-12-21');

        final report = await engine.parse(
          input: 'report for last week between 50 and 300',
          context: context,
        );
        expect(report, isA<AiReportCommand>());
        final reportCmd = report as AiReportCommand;
        expect(reportCmd.minAmountMinor, 5000);
        expect(reportCmd.maxAmountMinor, 30000);
        expect(reportCmd.dateRange?.startDateKey, '2026-12-21');

        final under = await engine.parse(
          input: 'expenses under 50 last week',
          context: context,
        );
        expect(under, isA<AiAggregateCommand>());
        expect((under as AiAggregateCommand).filter.maxAmountMinor, 5000);
      },
    );

    test('report supports note and amount filters', () async {
      final cmd = AiReportCommand(
        spaceId: 'all',
        dateRange: BilingualParser.extractDateRange('last week', now)?.range,
        noteQuery: 'coffee',
        minAmountMinor: 4000,
        rawInput: 'coffee report last week over 60',
        engineSource: 'test',
      );
      final report = (execute(cmd).payload as AiReportPayload).report;
      expect(report.expenseMinor, 5000);
      expect(report.transactionCount, 1);
      expect(report.transactions.single.id, 'dec23');
    });

    test('aggregate supports weekly grouping', () async {
      final cmd = await engine.parse(
        input: 'expenses last 2 weeks by week',
        context: context,
      );
      expect(cmd, isA<AiAggregateCommand>());
      final agg = cmd as AiAggregateCommand;
      expect(agg.groupBy, AiGroupBy.week);
      final payload = execute(cmd).payload as AiAggregatePayload;
      expect(payload.periodStartDateKey, isNotNull);
      expect(payload.breakdown, isNotEmpty);
      expect(
        payload.breakdown.fold<int>(0, (sum, b) => sum + b.amountMinor),
        27000,
      );
    });
  });
}
