import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/bilingual_parser.dart';
import 'package:rofin/core/ai/built_in_nlu_engine.dart';
import 'package:rofin/core/ai/financial_query_executor.dart';
import 'package:rofin/core/ai/local_llm_adapter.dart';
import 'package:rofin/core/ai/offline_voice_service.dart';
import 'package:rofin/core/database/seed_service.dart';
import 'package:rofin/core/models/budget.dart';
import 'package:rofin/core/models/enums.dart';
import 'package:rofin/core/models/txn.dart';
import 'package:rofin/core/services/finance_service.dart';
import 'package:rofin/core/providers/app_providers.dart';
import 'package:rofin/core/theme/app_theme.dart';
import 'package:rofin/features/assistant/assistant_cards.dart';
import 'package:rofin/l10n/generated/app_localizations.dart';

Txn _txn({
  required String id,
  required TxnType type,
  required int amountMinor,
  String spaceId = 'space_personal',
  String? categoryId,
  String dateKey = '2026-12-05',
  String note = '',
}) {
  final now = DateTime(2026, 12, 5, 10);
  return Txn(
    id: id,
    type: type,
    amountMinor: amountMinor,
    dateKey: dateKey,
    accountId: 'account_cash',
    spaceId: spaceId,
    categoryId: categoryId,
    note: note,
    createdAt: now,
    updatedAt: now,
  );
}

class _FakeLlmRuntime implements LocalLlmRuntime {
  _FakeLlmRuntime(this.response);

  String? response;
  bool called = false;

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
  final now = DateTime(2026, 12, 8);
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
      id: 'dec_groc',
      type: TxnType.expense,
      amountMinor: 15000,
      categoryId: 'cat_groceries',
      dateKey: '2026-12-03',
    ),
    _txn(
      id: 'nov_dining',
      type: TxnType.expense,
      amountMinor: 10000,
      categoryId: 'cat_dining',
      dateKey: '2026-11-05',
    ),
    _txn(
      id: 'oct_transport',
      type: TxnType.expense,
      amountMinor: 5000,
      categoryId: 'cat_transport',
      dateKey: '2026-10-10',
    ),
    _txn(
      id: 'jan_salary',
      type: TxnType.income,
      amountMinor: 20000,
      categoryId: 'cat_salary',
      dateKey: '2026-01-15',
    ),
    _txn(
      id: 'dec25_expense',
      type: TxnType.expense,
      amountMinor: 30000,
      categoryId: 'cat_shopping',
      dateKey: '2025-12-01',
    ),
    _txn(
      id: 'dec_biz',
      type: TxnType.expense,
      amountMinor: 40000,
      spaceId: 'space_business',
      categoryId: 'cat_supplies',
      dateKey: '2026-12-04',
    ),
    _txn(
      id: 'nov_biz_income',
      type: TxnType.income,
      amountMinor: 50000,
      spaceId: 'space_business',
      categoryId: 'cat_sales',
      dateKey: '2026-11-20',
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

  group('flexible date ranges', () {
    test('parses explicit ISO ranges and month ranges', () {
      final iso = BilingualParser.extractDateRange(
        'from 2026-01-15 to 2026-03-20',
        now,
      );
      expect(iso?.range.startDateKey, '2026-01-15');
      expect(iso?.range.endDateKey, '2026-03-20');

      final months = BilingualParser.extractDateRange(
        'between January 2026 and March 2026',
        now,
      );
      expect(months?.range.startDateKey, '2026-01-01');
      expect(months?.range.endDateKey, '2026-03-31');
    });

    test('parses weeks, years, quarters and since', () {
      final weeks = BilingualParser.extractDateRange('last 2 weeks', now);
      expect(weeks?.range.startDateKey, '2026-11-25');
      expect(weeks?.range.endDateKey, '2026-12-08');

      final years = BilingualParser.extractDateRange('last 2 years', now);
      expect(years?.range.startDateKey, '2025-01-01');
      expect(years?.range.endDateKey, '2026-12-31');

      final q1 = BilingualParser.extractDateRange('Q1 2026', now);
      expect(q1?.range.startDateKey, '2026-01-01');
      expect(q1?.range.endDateKey, '2026-03-31');

      final arQuarter = BilingualParser.extractDateRange(
        'الربع الثاني 2026',
        now,
      );
      expect(arQuarter?.range.startDateKey, '2026-04-01');
      expect(arQuarter?.range.endDateKey, '2026-06-30');

      final since = BilingualParser.extractDateRange('since 2026-11-01', now);
      expect(since?.range.startDateKey, '2026-11-01');
      expect(since?.range.endDateKey, '2026-12-08');

      final until = BilingualParser.extractDateRange('until 2026-11-30', now);
      expect(until?.range.endDateKey, '2026-11-30');
      expect(BilingualParser.previousRange(until!.range), isNull);

      final year = BilingualParser.extractDateRange('report for 2025', now);
      expect(year?.range.startDateKey, '2025-01-01');
      expect(year?.range.endDateKey, '2025-12-31');

      final single = BilingualParser.extractDateRange(
        'expenses on 2026-12-05',
        now,
      );
      expect(single?.range.startDateKey, '2026-12-05');
      expect(single?.range.endDateKey, '2026-12-05');
    });

    test(
      'bare period queries do not mistake names or years for amounts',
      () async {
        final yearQuery = await engine.parse(
          input: 'show expenses in 2026',
          context: context,
        );
        expect(yearQuery, isA<AiAggregateCommand>());
        final agg = yearQuery as AiAggregateCommand;
        expect(agg.filter.dateRange?.startDateKey, '2026-01-01');
        expect(agg.filter.dateRange?.endDateKey, '2026-12-31');
        expect(agg.filter.type, TxnType.expense);

        final bare = await engine.parse(
          input: 'expenses 2026',
          context: context,
        );
        expect(bare, isA<AiAggregateCommand>());
        expect(
          (bare as AiAggregateCommand).filter.dateRange?.startDateKey,
          '2026-01-01',
        );

        final report = await engine.parse(
          input: 'report for January 2026',
          context: context,
        );
        expect(report, isA<AiReportCommand>());
        expect(
          (report as AiReportCommand).dateRange?.startDateKey,
          '2026-01-01',
        );

        final add = await engine.parse(
          input: 'spent 2026 on rent',
          context: context,
        );
        expect(add, isA<AiAddCommand>());
        expect((add as AiAddCommand).draft.amountMinor, 202600);
      },
    );
  });

  group('comparisons and reports', () {
    test('parses explicit period comparisons in English and Arabic', () async {
      final en = await engine.parse(
        input: 'compare spending this month vs last month',
        context: context,
      );
      expect(en, isA<AiAggregateCommand>());
      final agg = en as AiAggregateCommand;
      expect(agg.filter.type, TxnType.expense);
      expect(agg.filter.dateRange?.startDateKey, '2026-12-01');
      expect(agg.comparisonDateRange?.startDateKey, '2026-11-01');
      expect(agg.comparePreviousPeriod, isTrue);
      expect(agg.compareSpaces, isFalse);

      final ar = await engine.parse(
        input: 'قارن بين مصروفات هذا الشهر والشهر الماضي',
        context: AiContext(
          spaces: spaces,
          accounts: accounts,
          categories: categories,
          activeSpaceId: 'all',
          currencyCode: 'EGP',
          locale: 'ar',
          now: now,
        ),
      );
      expect(ar, isA<AiAggregateCommand>());
      final aggAr = ar as AiAggregateCommand;
      expect(aggAr.filter.dateRange?.monthKey, '2026-12');
      expect(aggAr.comparisonDateRange?.monthKey, '2026-11');

      final arBi = await engine.parse(
        input: 'قارن مصروفات الشهر ده بالشهر اللي فات',
        context: AiContext(
          spaces: spaces,
          accounts: accounts,
          categories: categories,
          activeSpaceId: 'all',
          currencyCode: 'EGP',
          locale: 'ar',
          now: now,
        ),
      );
      expect(arBi, isA<AiAggregateCommand>());
      final arBiAgg = arBi as AiAggregateCommand;
      expect(arBiAgg.filter.dateRange?.monthKey, '2026-12');
      expect(arBiAgg.comparisonDateRange?.monthKey, '2026-11');
      expect(arBiAgg.comparePreviousPeriod, isTrue);

      final arDifference = BilingualParser.extractComparisonRanges(
        'الفرق بين مصروفات الشهر ده والشهر اللي فات',
        now,
      );
      expect(arDifference?.current.range.monthKey, '2026-12');
      expect(arDifference?.previous?.range.monthKey, '2026-11');

      final yearComparison = BilingualParser.extractComparisonRanges(
        'compare spending 2025 vs 2026',
        now,
      );
      expect(yearComparison?.current.range.startDateKey, '2025-01-01');
      expect(yearComparison?.previous?.range.startDateKey, '2026-01-01');
    });

    test(
      'shifts identical previous-period wording to the prior window',
      () async {
        final cmd = await engine.parse(
          input: 'compare last 3 months with previous 3 months',
          context: context,
        );
        final agg = cmd as AiAggregateCommand;
        expect(agg.filter.dateRange?.startDateKey, '2026-10-01');
        expect(agg.filter.dateRange?.endDateKey, '2026-12-31');
        expect(agg.comparisonDateRange?.startDateKey, '2026-07-01');
        expect(agg.comparisonDateRange?.endDateKey, '2026-09-30');
      },
    );

    test('executes period comparison values', () async {
      final cmd = await engine.parse(
        input: 'compare spending this month vs last month',
        context: context,
      );
      final result = execute(cmd);
      final payload = result.payload as AiAggregatePayload;
      expect(payload.totalMinor, 55000);
      expect(payload.previousPeriodMinor, 10000);
      expect(payload.previousPeriodLabelEn, contains('2026'));
      expect(result.messageEn, contains('Previous period'));
    });

    test('filters reports and toggles budgets', () async {
      final cmd = await engine.parse(
        input: 'report for groceries this month without budgets',
        context: context,
      );
      expect(cmd, isA<AiReportCommand>());
      final reportCmd = cmd as AiReportCommand;
      expect(reportCmd.categoryId, 'cat_groceries');
      expect(reportCmd.includeBudgets, isFalse);

      final result = execute(reportCmd);
      final report = (result.payload as AiReportPayload).report;
      expect(report.expenseMinor, 15000);
      expect(report.incomeMinor, 0);
      expect(report.budgetProgress, isEmpty);
      expect(report.topExpenseCategories.single.categoryId, 'cat_groceries');
    });

    test('report comparison uses an arbitrary previous range', () async {
      final cmd = await engine.parse(
        input: 'compare report this month vs last month',
        context: context,
      );
      expect(cmd, isA<AiReportCommand>());
      final reportCmd = cmd as AiReportCommand;
      expect(reportCmd.comparisonDateRange?.monthKey, '2026-11');
      final report = (execute(reportCmd).payload as AiReportPayload).report;
      expect(report.previousIncomeMinor, 50000);
      expect(report.previousExpenseMinor, 10000);
    });
  });

  group('LLM schema and hybrid escalation', () {
    test('salvages malformed JSON with prose and trailing commas', () {
      final parsed = LocalLlmSchema.parseJsonResponse(
        jsonText: '''
Here is the command:
{"intent":"add","type":"expense","amount":80,"spaceId":"space_personal","accountId":"account_cash","toAccountId":null,"categoryId":"cat_dining","dateKey":"2026-12-08","note":"coffee",}
Done.''',
        rawInput: 'spent 80 on coffee',
        context: context,
        engineSource: 'local_llm',
      );
      expect(parsed, isA<AiAddCommand>());
      expect((parsed! as AiAddCommand).draft.categoryId, 'cat_dining');
    });

    test('parses comparison flags from LLM output', () {
      final parsed = LocalLlmSchema.parseJsonResponse(
        jsonText: '{"intent":"aggregate","type":"expense","amount":null,"spaceId":"all","accountId":null,"toAccountId":null,"categoryId":null,"dateKey":null,"note":"","metric":"compare","groupBy":"none","startDateKey":"2026-12-01","endDateKey":"2026-12-31","latestOnly":false,"comparePreviousPeriod":true,"comparisonStartDateKey":"2026-11-01","comparisonEndDateKey":"2026-11-30"}',
        rawInput: 'compare this month vs last month',
        context: context,
        engineSource: 'local_llm',
      );
      expect(parsed, isA<AiAggregateCommand>());
      final agg = parsed as AiAggregateCommand;
      expect(agg.comparePreviousPeriod, isTrue);
      expect(agg.comparisonDateRange?.startDateKey, '2026-11-01');
      expect(agg.comparisonDateRange?.endDateKey, '2026-11-30');
    });

    test('salvages tolerant dates and ignores bad query filter IDs', () {
      final parsed = LocalLlmSchema.parseJsonResponse(
        jsonText: '{"intent":"query","type":"spending","spaceId":"space_business","accountId":"bad_account","categoryId":"bad_category","dateKey":"today","startDateKey":"2026/1/5","endDateKey":"2026-02-10T23:59:00","comparisonStartDateKey":"bad","comparisonEndDateKey":null,"metric":"total"}',
        rawInput: 'spending in early 2026',
        context: context,
        engineSource: 'local_llm',
      );
      expect(parsed, isA<AiAggregateCommand>());
      final agg = parsed! as AiAggregateCommand;
      expect(agg.filter.spaceId, 'space_business');
      expect(agg.filter.accountId, isNull);
      expect(agg.filter.categoryId, isNull);
      expect(agg.filter.dateRange?.startDateKey, '2026-01-05');
      expect(agg.filter.dateRange?.endDateKey, '2026-02-10');
      expect(agg.metric, AiAggregateMetric.sum);
      expect(agg.filter.type, TxnType.expense);
    });

    test('prompt includes requested quarter and comparison periods', () {
      final quarter = LocalLlmSchema.buildSystemPrompt(
        context,
        userInput: 'average expenses Q1 2026',
      );
      expect(quarter, contains('"startDateKey":"2026-01-01"'));
      expect(quarter, contains('"endDateKey":"2026-03-31"'));

      final comparison = LocalLlmSchema.buildSystemPrompt(
        context,
        userInput: 'compare spending this month vs last month',
      );
      expect(comparison, contains('"comparePreviousPeriod":true'));
      expect(comparison, contains('"comparisonStartDateKey":"2026-11-01"'));
      expect(comparison, contains('"comparisonEndDateKey":"2026-11-30"'));
    });

    test('hybrid mode escalates queries to the local LLM', () async {
      final llm = _FakeLlmRuntime(
        '{"intent":"aggregate","type":"expense","amount":null,"spaceId":"space_business","accountId":null,"toAccountId":null,"categoryId":null,"dateKey":null,"note":"","metric":"average","groupBy":"none","startDateKey":"2026-01-01","endDateKey":"2026-03-31","latestOnly":false}',
      );
      final hybrid = HybridLocalAiEngine(
        llmRuntime: llm,
        mode: AiEngineMode.hybridLocalLlm,
      );
      final cmd = await hybrid.parse(
        input: 'Total business expenses this month',
        context: context,
      );
      expect(llm.called, isTrue);
      expect(cmd, isA<AiAggregateCommand>());
      final agg = cmd as AiAggregateCommand;
      expect(agg.engineSource, 'local_llm');
      expect(agg.metric, AiAggregateMetric.average);
      // The deterministic parser keeps the explicit "this month" period even
      // when the model hallucinates another date range.
      expect(agg.filter.dateRange?.startDateKey, '2026-12-01');
      expect(agg.filter.dateRange?.endDateKey, '2026-12-31');
      expect(agg.filter.spaceId, 'space_business');

      // Without an explicit period in the input, the LLM's parsed range wins.
      final ranged = await hybrid.parse(
        input: 'Average business expenses',
        context: context,
      );
      final rangedAgg = ranged as AiAggregateCommand;
      expect(rangedAgg.engineSource, 'local_llm');
      expect(rangedAgg.filter.dateRange?.startDateKey, '2026-01-01');

      llm.response = 'not json at all';
      final fallback = await hybrid.parse(
        input: 'Total business expenses this month',
        context: context,
      );
      expect(fallback.engineSource, 'built_in_nlu');
    });
  });

  test('normalizePcmSamples boosts quiet speech without clipping', () {
    final quiet = Float32List.fromList(<double>[0.1, -0.2, 0.05]);
    final boosted = normalizePcmSamples(quiet);
    expect(boosted[0], closeTo(0.4, 1e-6));
    expect(boosted[1], closeTo(-0.8, 1e-6));
    expect(boosted[2], closeTo(0.2, 1e-6));

    final loud = Float32List.fromList(<double>[0.95, -0.5]);
    final unchanged = normalizePcmSamples(loud);
    expect(unchanged[0], closeTo(0.95, 1e-6));
  });

  testWidgets('report and aggregate cards fit narrow Arabic layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final aggregate = AiAggregatePayload(
      metric: AiAggregateMetric.compare,
      currencyCode: 'EGP',
      periodLabelEn: 'December 2026',
      periodLabelAr: 'ديسمبر ٢٠٢٦',
      periodStartDateKey: '2026-12-01',
      periodEndDateKey: '2026-12-31',
      spaceLabelEn: 'All spaces',
      spaceLabelAr: 'كل المساحات',
      totalMinor: 5500000,
      count: 12,
      averageMinor: 100000,
      maxMinor: 400000,
      minMinor: 5000,
      incomeMinor: 5000000,
      expenseMinor: 5500000,
      previousPeriodMinor: 1000000,
      previousPeriodLabelEn: 'November 2026',
      previousPeriodLabelAr: 'نوفمبر ٢٠٢٦',
      previousPeriodCount: 8,
      breakdown: <AiBreakdownItem>[
        AiBreakdownItem(
          id: 'cat_supplies',
          labelEn: 'Supplies',
          labelAr: 'مستلزمات',
          amountMinor: 4000000,
          count: 2,
          colorValue: 0xFF2E8B57,
          iconKey: 'groceries',
        ),
      ],
      matchedTransactions: const <Txn>[],
      accountBalances: const <AccountBalance>[],
      spaceSummaries: <AiSpaceSummary>[
        AiSpaceSummary(
          space: spaces.first,
          incomeMinor: 5000000,
          expenseMinor: 5500000,
          count: 12,
        ),
      ],
    );

    final report = AiFinancialReport(
      periodLabelEn: 'December 2026',
      periodLabelAr: 'ديسمبر ٢٠٢٦',
      periodStartDateKey: '2026-12-01',
      periodEndDateKey: '2026-12-31',
      spaceId: 'all',
      spaceLabelEn: 'All spaces',
      spaceLabelAr: 'كل المساحات',
      currencyCode: 'EGP',
      incomeMinor: 5000000,
      expenseMinor: 5500000,
      transferMinor: 0,
      transactionCount: 12,
      spaceSummaries: <AiSpaceSummary>[
        AiSpaceSummary(
          space: spaces.first,
          incomeMinor: 5000000,
          expenseMinor: 5500000,
          count: 12,
        ),
      ],
      topExpenseCategories: const <CategoryTotal>[],
      topIncomeCategories: const <CategoryTotal>[],
      accountBalances: const <AccountBalance>[],
      budgetProgress: const <BudgetProgress>[],
      transactions: const <Txn>[],
      previousIncomeMinor: 5000000,
      previousExpenseMinor: 1000000,
      groupBy: AiGroupBy.day,
      periodBreakdown: const <AiPeriodBreakdown>[
        AiPeriodBreakdown(
          bucketKey: '2026-12-01',
          labelEn: 'December 1, 2026',
          labelAr: '١ ديسمبر ٢٠٢٦',
          incomeMinor: 5000000,
          expenseMinor: 5500000,
          transferMinor: 0,
          count: 12,
        ),
      ],
    );

    for (final locale in const <Locale>[Locale('en'), Locale('ar')]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [currencyCodeProvider.overrideWithValue('EGP')],
          child: MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            theme: AppTheme.light(locale.languageCode),
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: <Widget>[
                  AssistantAggregateCard(payload: aggregate),
                  const SizedBox(height: 12),
                  AssistantReportCard(report: report),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
