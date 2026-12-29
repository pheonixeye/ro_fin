import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/llm/fllama_local_llm_runtime.dart';
import 'package:rofin/core/ai/local_llm_adapter.dart';
import 'package:rofin/core/database/seed_service.dart';
import 'package:rofin/core/models/account.dart';
import 'package:rofin/core/models/category.dart';
import 'package:rofin/core/models/enums.dart';
import 'package:rofin/core/models/space.dart';

AiContext _context({
  String activeSpaceId = 'space_personal',
  List<Space>? spaces,
  List<Account>? accounts,
  List<Category>? categories,
  DateTime? now,
}) {
  return AiContext(
    spaces: spaces ?? SeedService.defaultSpaces(),
    accounts: accounts ?? SeedService.defaultAccounts('EGP'),
    categories: categories ?? SeedService.defaultCategories(),
    activeSpaceId: activeSpaceId,
    currencyCode: 'EGP',
    locale: 'en',
    now: now ?? DateTime(2026, 12, 8),
  );
}

String _commandJson([Map<String, Object?> overrides = const {}]) {
  const base = <String, Object?>{
    'intent': 'add',
    'type': 'expense',
    'amount': 80,
    'spaceId': 'space_personal',
    'accountId': 'account_cash',
    'toAccountId': null,
    'categoryId': 'cat_dining',
    'dateKey': '2026-12-08',
    'note': 'coffee',
    'metric': null,
    'groupBy': 'none',
    'startDateKey': null,
    'endDateKey': null,
    'latestOnly': false,
  };
  return jsonEncode(<String, Object?>{...base, ...overrides});
}

AiParsedCommand? _parse(
  String json, {
  AiContext? context,
  String rawInput = 'spent 80 on coffee',
}) {
  return LocalLlmSchema.parseJsonResponse(
    jsonText: json,
    rawInput: rawInput,
    context: context ?? _context(),
    engineSource: 'test',
  );
}

void main() {
  test('command schema is valid JSON and matches the parser fields', () {
    final decoded = jsonDecode(kRofinCommandJsonSchema);
    expect(decoded, isA<Map<String, dynamic>>());

    final schema = decoded as Map<String, dynamic>;
    expect(schema['type'], 'object');
    expect(schema['additionalProperties'], isFalse);

    final properties = schema['properties'] as Map<String, dynamic>;
    const parserFields = <String>[
      'intent',
      'type',
      'amount',
      'spaceId',
      'accountId',
      'toAccountId',
      'categoryId',
      'dateKey',
      'note',
      'metric',
      'groupBy',
      'startDateKey',
      'endDateKey',
      'latestOnly',
    ];

    expect(properties.keys, containsAll(parserFields));
    expect(schema['required'], containsAll(parserFields));
  });

  test('low-memory defaults stay inside the Phase 1 budget', () {
    const options = FllamaRuntimeOptions();
    expect(options.contextSize, lessThanOrEqualTo(1024));
    expect(options.maxTokens, lessThanOrEqualTo(192));
    expect(options.numGpuLayers, 0);
  });

  group('prompt', () {
    test('is pre-filtered by active space and command type', () {
      final prompt = LocalLlmSchema.buildSystemPrompt(
        _context(),
        userInput: 'spent 80 EGP on coffee today',
      );

      expect(prompt, contains('cat_dining'));
      expect(prompt, contains('account_cash'));
      expect(prompt, contains('space_personal'));
      expect(prompt, contains('Likely category'));
      expect(prompt, isNot(contains('cat_business_rent')));
      expect(prompt, isNot(contains('cat_salary')));
      expect(prompt, isNot(contains('"categoryId":""')));
      expect(prompt.length, lessThan(2300));
    });

    test('uses the deterministic category match to narrow the catalog', () {
      final prompt = LocalLlmSchema.buildSystemPrompt(
        _context(),
        userInput: 'أضف 250 جنيه غداء اليوم',
      );

      expect(
        prompt,
        contains('Likely category (prefer if it fits): cat_dining'),
      );
      expect(prompt, contains('Expense categories:'));
      expect(prompt, isNot(contains('Income categories:')));
      expect(prompt, isNot(contains('cat_salary')));
      expect(prompt, isNot(contains('"type":"income"')));
    });

    test('routes query and report prompts to the matching example', () {
      final query = LocalLlmSchema.buildSystemPrompt(
        _context(),
        userInput: 'how much did I spend last month?',
      );
      expect(query, contains('"intent":"aggregate"'));
      expect(query, contains('"startDateKey":"2026-11-01"'));
      expect(query, contains('"endDateKey":"2026-11-30"'));
      expect(query, isNot(contains('"intent":"add"')));

      final report = LocalLlmSchema.buildSystemPrompt(
        _context(),
        userInput: 'give me a report for this month',
      );
      expect(report, contains('"intent":"report"'));
      expect(report, contains('"startDateKey":"2026-12-01"'));
      expect(report, contains('"endDateKey":"2026-12-31"'));
      expect(report, isNot(contains('"intent":"add"')));
    });

    test(
      'prompt uses requested week dates and never invents a month fallback',
      () {
        final week = LocalLlmSchema.buildSystemPrompt(
          _context(),
          userInput: 'report for last week',
        );
        expect(week, contains('Requested period: 2026-11-30..2026-12-06'));
        expect(week, contains('"intent":"report"'));
        expect(week, contains('"startDateKey":"2026-11-30"'));
        expect(week, contains('"endDateKey":"2026-12-06"'));

        final unknown = LocalLlmSchema.buildSystemPrompt(
          _context(),
          userInput: 'give me a report for some unclear timeframe',
        );
        expect(unknown, isNot(contains('Requested period: 2026-12-')));
        expect(unknown, contains('Never default to a month'));
        expect(unknown, contains('period'));
      },
    );

    test('keeps Arabic and English examples for untyped input', () {
      final prompt = LocalLlmSchema.buildSystemPrompt(_context());

      expect(prompt, contains('"note":"غداء"'));
      expect(prompt, contains('"note":"salary"'));
      expect(prompt, contains('"type":"transfer"'));
    });

    test('excludes archived entities', () {
      final categories = SeedService.defaultCategories();
      final archived = categories.first.copyWith(archived: true);
      final prompt = LocalLlmSchema.buildSystemPrompt(
        _context(categories: <Category>[archived, ...categories.skip(1)]),
        userInput: 'spent 80 on coffee',
      );

      expect(prompt, isNot(contains(archived.id)));
    });
  });

  group('parser', () {
    test('accepts a grounded expense and preserves the note', () {
      final parsed = _parse(_commandJson());

      expect(parsed, isA<AiAddCommand>());
      final draft = (parsed! as AiAddCommand).draft;
      expect(draft.type, TxnType.expense);
      expect(draft.amountMinor, 8000);
      expect(draft.spaceId, 'space_personal');
      expect(draft.accountId, 'account_cash');
      expect(draft.categoryId, 'cat_dining');
      expect(draft.dateKey, '2026-12-08');
      expect(draft.note, 'coffee');
      expect(draft.confidence, 0.9);
    });

    test('rejects literal placeholder and unknown IDs', () {
      expect(
        _parse(_commandJson(<String, Object?>{'accountId': 'string'})),
        isNull,
      );
      expect(
        _parse(_commandJson(<String, Object?>{'spaceId': 'space_made_up'})),
        isNull,
      );
      expect(
        _parse(_commandJson(<String, Object?>{'categoryId': 'cat_made_up'})),
        isNull,
      );
    });

    test('grounds a confused category in the bilingual synonym map', () {
      final arabic = _parse(
        _commandJson(<String, Object?>{'categoryId': 'cat_groceries'}),
        rawInput: 'أضف 250 جنيه غداء اليوم',
      );
      expect(arabic, isA<AiAddCommand>());
      expect((arabic! as AiAddCommand).draft.categoryId, 'cat_dining');

      final english = _parse(
        _commandJson(<String, Object?>{'categoryId': 'cat_groceries'}),
        rawInput: 'spent 80 EGP on coffee today',
      );
      expect(english, isA<AiAddCommand>());
      expect((english! as AiAddCommand).draft.categoryId, 'cat_dining');
    });

    test('keeps a valid category when the input has no synonym match', () {
      final parsed = _parse(
        _commandJson(<String, Object?>{'categoryId': 'cat_shopping'}),
        rawInput: 'spent 80 EGP at the mall today',
      );

      expect(parsed, isA<AiAddCommand>());
      expect((parsed! as AiAddCommand).draft.categoryId, 'cat_shopping');
    });

    test('fills a missing category from the input when one matches', () {
      final parsed = _parse(
        _commandJson(<String, Object?>{'categoryId': null}),
        rawInput: 'spent 80 EGP on coffee today',
      );

      expect(parsed, isA<AiAddCommand>());
      expect((parsed! as AiAddCommand).draft.categoryId, 'cat_dining');
    });

    test('clears a placeholder note instead of persisting it', () {
      final parsed = _parse(_commandJson(<String, Object?>{'note': 'string'}));

      expect(parsed, isA<AiAddCommand>());
      expect((parsed! as AiAddCommand).draft.note, isEmpty);
    });

    test('rejects a category whose kind does not match the type', () {
      expect(
        _parse(_commandJson(<String, Object?>{'categoryId': 'cat_salary'})),
        isNull,
      );
    });

    test('accepts a transfer between two different accounts', () {
      final parsed = _parse(
        _commandJson(<String, Object?>{
          'type': 'transfer',
          'categoryId': null,
          'toAccountId': 'account_bank',
        }),
      );

      expect(parsed, isA<AiAddCommand>());
      final draft = (parsed! as AiAddCommand).draft;
      expect(draft.type, TxnType.transfer);
      expect(draft.accountId, 'account_cash');
      expect(draft.toAccountId, 'account_bank');
      expect(draft.categoryId, isNull);
    });

    test('rejects malformed transfers and stray destination accounts', () {
      expect(
        _parse(
          _commandJson(<String, Object?>{
            'type': 'transfer',
            'categoryId': null,
            'toAccountId': 'account_cash',
          }),
        ),
        isNull,
      );
      expect(
        _parse(
          _commandJson(<String, Object?>{
            'type': 'transfer',
            'toAccountId': 'account_bank',
          }),
        ),
        isNull,
      );
      expect(
        _parse(_commandJson(<String, Object?>{'toAccountId': 'account_bank'})),
        isNull,
      );
    });

    test('requires an amount for add commands', () {
      expect(_parse(_commandJson(<String, Object?>{'amount': null})), isNull);
      expect(_parse(_commandJson(<String, Object?>{'amount': 0})), isNull);
    });

    test('rejects invalid and impossible dates', () {
      expect(
        _parse(_commandJson(<String, Object?>{'dateKey': '08/12/2026'})),
        isNull,
      );
      expect(
        _parse(_commandJson(<String, Object?>{'dateKey': '2026-02-30'})),
        isNull,
      );
    });

    test('accepts an all-spaces aggregate with a date range', () {
      final parsed = _parse(
        _commandJson(<String, Object?>{
          'intent': 'aggregate',
          'amount': null,
          'spaceId': 'all',
          'accountId': null,
          'categoryId': null,
          'dateKey': null,
          'note': '',
          'metric': 'sum',
          'groupBy': 'none',
          'startDateKey': '2026-11-01',
          'endDateKey': '2026-11-30',
        }),
      );

      expect(parsed, isA<AiAggregateCommand>());
      final command = parsed! as AiAggregateCommand;
      expect(command.metric, AiAggregateMetric.sum);
      expect(command.filter.spaceId, 'all');
      expect(command.filter.dateRange?.startDateKey, '2026-11-01');
      expect(command.filter.dateRange?.endDateKey, '2026-11-30');
    });

    test('ignores a copied raw query in aggregate note filters', () {
      final parsed = _parse(
        _commandJson(<String, Object?>{
          'intent': 'aggregate',
          'amount': null,
          'spaceId': 'space_personal',
          'accountId': null,
          'categoryId': null,
          'dateKey': null,
          'note': 'how much did I spend last month?',
          'metric': 'sum',
          'startDateKey': '2026-11-01',
          'endDateKey': '2026-11-30',
        }),
      );

      expect(parsed, isA<AiAggregateCommand>());
      expect((parsed! as AiAggregateCommand).filter.noteQuery, isNull);
    });

    test('salvages a reversed query date range but rejects it on writes', () {
      final aggregate = _parse(
        _commandJson(<String, Object?>{
          'intent': 'aggregate',
          'amount': null,
          'spaceId': 'all',
          'startDateKey': '2026-12-01',
          'endDateKey': '2026-11-01',
        }),
      );
      expect(aggregate, isA<AiAggregateCommand>());
      final agg = aggregate! as AiAggregateCommand;
      expect(agg.filter.dateRange?.startDateKey, '2026-11-01');
      expect(agg.filter.dateRange?.endDateKey, '2026-12-01');

      expect(
        _parse(
          _commandJson(<String, Object?>{
            'intent': 'remove',
            'amount': null,
            'spaceId': 'all',
            'startDateKey': '2026-12-01',
            'endDateKey': '2026-11-01',
          }),
        ),
        isNull,
      );
    });

    test('leaves missing report dates unresolved for the executor', () {
      final parsed = _parse(
        _commandJson(<String, Object?>{
          'intent': 'report',
          'amount': null,
          'spaceId': 'all',
          'accountId': null,
          'categoryId': null,
          'dateKey': null,
          'note': '',
        }),
      );

      expect(parsed, isA<AiReportCommand>());
      expect((parsed! as AiReportCommand).dateRange, isNull);
      expect((parsed as AiReportCommand).groupBy, AiGroupBy.none);
    });

    test('resolves a canonical period code from the model', () {
      final parsed = _parse(
        _commandJson(<String, Object?>{
          'intent': 'report',
          'type': null,
          'amount': null,
          'spaceId': 'all',
          'accountId': null,
          'categoryId': null,
          'dateKey': null,
          'note': '',
          'period': 'last_week',
          'startDateKey': null,
          'endDateKey': null,
        }),
        rawInput: 'weekly report',
      );
      expect(parsed, isA<AiReportCommand>());
      final report = parsed! as AiReportCommand;
      expect(report.dateRange?.startDateKey, '2026-11-30');
      expect(report.dateRange?.endDateKey, '2026-12-06');
      expect(report.dateRange?.source, AiPeriodSource.llm);
      expect(report.dateRange?.periodCode, 'last_week');
    });

    test('parses report granularity, amount filters and note search', () {
      final parsed = _parse(
        _commandJson(<String, Object?>{
          'intent': 'report',
          'type': 'expense',
          'amount': null,
          'spaceId': 'all',
          'accountId': null,
          'categoryId': null,
          'dateKey': null,
          'note': '',
          'period': 'last_week',
          'groupBy': 'day',
          'minAmount': 50,
          'maxAmount': 500,
          'noteQuery': 'coffee',
        }),
        rawInput: 'report last week by day over 50 up to 500 coffee',
      );
      expect(parsed, isA<AiReportCommand>());
      final report = parsed! as AiReportCommand;
      expect(report.groupBy, AiGroupBy.day);
      expect(report.minAmountMinor, 5000);
      expect(report.maxAmountMinor, 50000);
      expect(report.noteQuery, 'coffee');
    });

    test('rejects unknown intents and archived records', () {
      expect(
        _parse(_commandJson(<String, Object?>{'intent': 'explode'})),
        isNull,
      );

      final accounts = SeedService.defaultAccounts('EGP');
      final archivedAccounts = <Account>[
        accounts.first.copyWith(archived: true),
        accounts.last,
      ];
      expect(
        _parse(_commandJson(), context: _context(accounts: archivedAccounts)),
        isNull,
      );

      final categories = SeedService.defaultCategories();
      final archivedCategories = <Category>[
        categories.first.copyWith(archived: true),
        ...categories.skip(1),
      ];
      expect(
        _parse(
          _commandJson(<String, Object?>{'categoryId': 'cat_groceries'}),
          context: _context(categories: archivedCategories),
        ),
        isNull,
      );
    });
  });
}
