import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/bilingual_parser.dart';
import 'package:rofin/core/ai/built_in_nlu_engine.dart';
import 'package:rofin/core/ai/local_llm_adapter.dart';
import 'package:rofin/core/database/seed_service.dart';
import 'package:rofin/core/models/enums.dart';

class _FakeLocalLlmRuntime implements LocalLlmRuntime {
  _FakeLocalLlmRuntime(this.response);

  final String? response;
  bool called = false;

  @override
  bool get isReady => true;

  @override
  String? get loadedModelPath => '/local/models/qwen.gguf';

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

AiContext _context({
  String activeSpaceId = 'all',
  String currencyCode = 'EGP',
  String locale = 'en',
}) {
  return AiContext(
    spaces: SeedService.defaultSpaces(),
    accounts: SeedService.defaultAccounts(currencyCode),
    categories: SeedService.defaultCategories(),
    activeSpaceId: activeSpaceId,
    currencyCode: currencyCode,
    locale: locale,
    now: DateTime(2026, 12, 8, 14, 0),
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('ar');
  });

  group('BilingualParser', () {
    test('extracts western, Arabic-Indic, suffix, and spoken amounts', () {
      expect(
        BilingualParser.extractAmount('spent 250.50 on lunch', currencyCode: 'EGP')
            ?.amountMinor,
        25050,
      );
      expect(
        BilingualParser.extractAmount('صرفت ١٢٥٠٫٧٥ جنيه', currencyCode: 'EGP')
            ?.amountMinor,
        125075,
      );
      expect(
        BilingualParser.extractAmount('received 1.5k sales', currencyCode: 'EGP')
            ?.amountMinor,
        150000,
      );
      expect(
        BilingualParser.extractAmount('صرفت ميتين وخمسين على بنزين', currencyCode: 'EGP')
            ?.amountMinor,
        25000,
      );
      expect(
        BilingualParser.extractAmount('استلمت الف ونص مبيعات', currencyCode: 'EGP')
            ?.amountMinor,
        150000,
      );
      expect(
        BilingualParser.extractAmount('paid two hundred fifty for supplies', currencyCode: 'EGP')
            ?.amountMinor,
        25000,
      );
    });

    test('extracts single dates and date ranges in English and Arabic', () {
      final now = DateTime(2026, 12, 8);
      expect(
        BilingualParser.extractSingleDate('paid yesterday', now)?.dateKey,
        '2026-12-07',
      );
      expect(
        BilingualParser.extractSingleDate('دفعت امبارح', now)?.dateKey,
        '2026-12-07',
      );
      expect(
        BilingualParser.extractSingleDate('on 2026-11-15', now)?.dateKey,
        '2026-11-15',
      );

      final lastMonth =
          BilingualParser.extractDateRange('report for last month', now)?.range;
      expect(lastMonth?.startDateKey, '2026-11-01');
      expect(lastMonth?.endDateKey, '2026-11-30');

      final arLast3Months =
          BilingualParser.extractDateRange('تقرير اخر 3 شهور', now)?.range;
      expect(arLast3Months?.startDateKey, '2026-10-01');
      expect(arLast3Months?.endDateKey, '2026-12-31');
    });
  });

  group('BuiltInFinancialNluEngine', () {
    const engine = BuiltInFinancialNluEngine();

    test('parses English expense into personal space with category and account', () async {
      final cmd = await engine.parse(
        input: 'Spent 120 on coffee from cash personal yesterday',
        context: _context(),
      );

      expect(cmd, isA<AiAddCommand>());
      final add = cmd as AiAddCommand;
      expect(add.draft.type, TxnType.expense);
      expect(add.draft.amountMinor, 12000);
      expect(add.draft.spaceId, 'space_personal');
      expect(add.draft.accountId, 'account_cash');
      expect(add.draft.categoryId, 'cat_dining');
      expect(add.draft.dateKey, '2026-12-07');
    });

    test('parses Arabic business income command', () async {
      final cmd = await engine.parse(
        input: 'استلمت 8500 مبيعات في البنك للشغل النهارده',
        context: _context(locale: 'ar'),
      );

      expect(cmd, isA<AiAddCommand>());
      final add = cmd as AiAddCommand;
      expect(add.draft.type, TxnType.income);
      expect(add.draft.amountMinor, 850000);
      expect(add.draft.spaceId, 'space_business');
      expect(add.draft.accountId, 'account_bank');
      expect(add.draft.categoryId, 'cat_sales');
      expect(add.draft.dateKey, '2026-12-08');
    });

    test('parses Arabic transfer between bank and cash', () async {
      final cmd = await engine.parse(
        input: 'حولت 2000 من البنك إلى الكاش',
        context: _context(locale: 'ar'),
      );

      expect(cmd, isA<AiAddCommand>());
      final add = cmd as AiAddCommand;
      expect(add.draft.type, TxnType.transfer);
      expect(add.draft.amountMinor, 200000);
      expect(add.draft.accountId, 'account_bank');
      expect(add.draft.toAccountId, 'account_cash');
    });

    test('parses remove commands in English and Arabic', () async {
      final en = await engine.parse(
        input: 'Delete my last expense',
        context: _context(),
      );
      expect(en, isA<AiRemoveCommand>());
      final enRem = en as AiRemoveCommand;
      expect(enRem.filter.type, TxnType.expense);
      expect(enRem.filter.latestOnly, isTrue);

      final ar = await engine.parse(
        input: 'احذف معاملة 150 قهوة',
        context: _context(locale: 'ar'),
      );
      expect(ar, isA<AiRemoveCommand>());
      final arRem = ar as AiRemoveCommand;
      expect(arRem.filter.exactAmountMinor, 15000);
      expect(arRem.filter.categoryId, 'cat_dining');
    });

    test('parses aggregate and comparison queries', () async {
      final en = await engine.parse(
        input: 'How much did I spend on business last month?',
        context: _context(),
      );
      expect(en, isA<AiAggregateCommand>());
      final agg = en as AiAggregateCommand;
      expect(agg.metric, AiAggregateMetric.sum);
      expect(agg.filter.type, TxnType.expense);
      expect(agg.filter.spaceId, 'space_business');
      expect(agg.filter.dateRange?.monthKey, '2026-11');

      final arCompare = await engine.parse(
        input: 'قارن بين الشخصي والعمل هذا الشهر',
        context: _context(locale: 'ar'),
      );
      expect(arCompare, isA<AiAggregateCommand>());
      final cmp = arCompare as AiAggregateCommand;
      expect(cmp.compareSpaces, isTrue);
      expect(cmp.filter.spaceId, 'all');
    });

    test('parses report generation commands', () async {
      final cmd = await engine.parse(
        input: 'اعمل تقرير العمل الشهر الماضي',
        context: _context(locale: 'ar'),
      );
      expect(cmd, isA<AiReportCommand>());
      final report = cmd as AiReportCommand;
      expect(report.spaceId, 'space_business');
      expect(report.dateRange?.monthKey, '2026-11');
    });
  });

  group('HybridLocalAiEngine', () {
    test('delegates unknown utterance to LocalLlmRuntime in hybrid mode', () async {
      final llm = _FakeLocalLlmRuntime(
        '{"intent":"aggregate","type":"expense","spaceId":"space_business","metric":"average","groupBy":"category"}',
      );
      final hybrid = HybridLocalAiEngine(
        llmRuntime: llm,
        mode: AiEngineMode.hybridLocalLlm,
      );

      final cmd = await hybrid.parse(
        input: 'what is the typical client outlay',
        context: _context(),
      );

      expect(llm.called, isTrue);
      expect(cmd, isA<AiAggregateCommand>());
      final agg = cmd as AiAggregateCommand;
      expect(agg.metric, AiAggregateMetric.average);
      expect(agg.filter.spaceId, 'space_business');
      expect(agg.engineSource, 'local_llm');
    });

    test('does not invoke LLM when builtInNlu handles the command', () async {
      final llm = _FakeLocalLlmRuntime('{}');
      final hybrid = HybridLocalAiEngine(
        llmRuntime: llm,
        mode: AiEngineMode.hybridLocalLlm,
      );

      final cmd = await hybrid.parse(
        input: 'Spent 90 on groceries',
        context: _context(),
      );

      expect(llm.called, isFalse);
      expect(cmd, isA<AiAddCommand>());
    });
  });
}
