import 'dart:convert';

import '../models/account.dart';
import '../models/category.dart';
import '../models/enums.dart';
import '../models/space.dart';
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
  static const Set<String> _placeholderIds = <String>{
    'string',
    'id',
    'unknown',
    'none',
    'null',
    'n/a',
    '...',
    'spaceid',
    'accountid',
    'toaccountid',
    'categoryid',
  };

  /// Builds a compact prompt with only the entities the model can choose from.
  ///
  /// The catalog is filtered by the active space (and by the type hinted in
  /// [userInput]) so a personal command does not pay for every business
  /// category, and vice versa. Every example uses a real ID from the catalog.
  static String buildSystemPrompt(AiContext context, {String? userInput}) {
    final activeSpace = context.spaces
        .where((s) => s.id == context.activeSpaceId)
        .firstOrNull;
    final spaces = context.spaces.where((s) => !s.archived).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final accounts = context.accounts.where((a) => !a.archived).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    var typeHint = _typeHint(userInput);
    final input = userInput?.trim() ?? '';
    final likelyCategory = _likelyCategory(
      input,
      context.categories,
      activeSpaceKind: activeSpace?.kind,
    );
    typeHint ??= switch (likelyCategory?.kind) {
      CategoryKind.expense => TxnType.expense,
      CategoryKind.income => TxnType.income,
      null => null,
    };
    final categories = context.categories.where((c) {
      if (c.archived) {
        return false;
      }
      if (typeHint == TxnType.transfer) {
        return false;
      }
      if (activeSpace != null && !c.appliesTo(activeSpace.kind)) {
        return false;
      }
      if (typeHint == TxnType.expense && c.kind != CategoryKind.expense) {
        return false;
      }
      if (typeHint == TxnType.income && c.kind != CategoryKind.income) {
        return false;
      }
      return true;
    }).toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final expenseCategories = categories
        .where((c) => c.kind == CategoryKind.expense)
        .toList();
    final incomeCategories = categories
        .where((c) => c.kind == CategoryKind.income)
        .toList();

    final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(input);
    final hasLatin = RegExp(r'[A-Za-z]').hasMatch(input);
    final normalizedInput = input.isEmpty
        ? ''
        : BilingualParser.normalize(input);
    final hasAmount =
        BilingualParser.extractAmount(
          input,
          currencyCode: context.currencyCode,
        ) !=
        null;
    final wantsReport = !hasAmount && _looksLikeReport(normalizedInput);
    final wantsQuery =
        !hasAmount &&
        !wantsReport &&
        (_looksLikeQuery(normalizedInput) ||
            BilingualParser.extractComparisonRanges(input, context.now) !=
                null ||
            BilingualParser.extractDateRange(input, context.now) != null);
    final requestedComparison = (wantsQuery || wantsReport)
        ? BilingualParser.extractComparisonRanges(input, context.now)
        : null;
    final requestedRange = (wantsQuery || wantsReport)
        ? (requestedComparison?.current.range ??
              BilingualParser.extractDateRange(input, context.now)?.range)
        : null;
    final includeBothNames = input.isEmpty || (hasArabic && hasLatin);
    String names(String en, String ar) {
      if (includeBothNames) {
        return '$en|$ar';
      }
      final primary = hasArabic ? ar : en;
      final fallback = hasArabic ? en : ar;
      return primary.isEmpty ? fallback : primary;
    }

    String spaceLine(Space s) => '${s.id}|${names(s.nameEn, s.nameAr)}';
    String accountLine(Account a) => '${a.id}|${names(a.nameEn, a.nameAr)}';
    String categoryLine(Category c) => '${c.id}|${names(c.nameEn, c.nameAr)}';

    final today = dateKey(context.now);
    final activeSpaceId =
        activeSpace?.id ??
        (context.activeSpaceId.isNotEmpty
            ? context.activeSpaceId
            : (spaces.isNotEmpty ? spaces.first.id : ''));
    final exampleSpaceId = activeSpaceId == 'all'
        ? (spaces.isNotEmpty ? spaces.first.id : '')
        : activeSpaceId;
    final exampleAccountId = accounts.isNotEmpty ? accounts.first.id : '';
    final exampleSecondAccountId = accounts.length > 1
        ? accounts[1].id
        : exampleAccountId;
    final exampleExpenseCategoryId =
        expenseCategories.where((c) => c.id == 'cat_dining').firstOrNull?.id ??
        (expenseCategories.isNotEmpty ? expenseCategories.first.id : '');
    final exampleIncomeCategoryId =
        incomeCategories.where((c) => c.id == 'cat_salary').firstOrNull?.id ??
        (incomeCategories.isNotEmpty ? incomeCategories.first.id : '');
    final lastMonthStart = dateKey(
      DateTime(context.now.year, context.now.month - 1, 1),
    );
    final lastMonthEnd = dateKey(
      DateTime(context.now.year, context.now.month, 0),
    );
    final thisMonthStart = dateKey(
      DateTime(context.now.year, context.now.month, 1),
    );
    final thisMonthEnd = dateKey(
      DateTime(context.now.year, context.now.month + 1, 0),
    );
    final categoryLines = <String>[
      if (expenseCategories.isNotEmpty)
        'Expense categories: ${expenseCategories.map(categoryLine).join('; ')}',
      if (incomeCategories.isNotEmpty)
        'Income categories: ${incomeCategories.map(categoryLine).join('; ')}',
    ];
    final categorySection = typeHint == TxnType.transfer
        ? 'Categories: none for transfers.'
        : categoryLines.isEmpty
        ? 'Categories: none.'
        : categoryLines.join('\n');
    final likelySection = likelyCategory == null
        ? ''
        : '\nLikely category (prefer if it fits): ${categoryLine(likelyCategory)}';
    String addExample({
      required String utterance,
      required String type,
      required int amount,
      required String? categoryId,
      required String? toAccountId,
      required String note,
    }) {
      final category = categoryId == null ? 'null' : '"$categoryId"';
      final toAccount = toAccountId == null ? 'null' : '"$toAccountId"';
      return '"$utterance" => {"intent":"add","type":"$type","amount":$amount,"spaceId":"$exampleSpaceId","accountId":"$exampleAccountId","toAccountId":$toAccount,"categoryId":$category,"dateKey":"$today","note":"$note","metric":null,"groupBy":"none","startDateKey":null,"endDateKey":null,"latestOnly":false}';
    }

    final queryType = typeHint == TxnType.income ? 'income' : 'expense';
    final lastMonth = _mentionsLastMonth(normalizedInput);
    final fallbackStart = lastMonth ? lastMonthStart : thisMonthStart;
    final fallbackEnd = lastMonth ? lastMonthEnd : thisMonthEnd;
    final queryStart =
        requestedRange?.startDateKey ??
        (requestedRange?.endDateKey != null ? '2000-01-01' : fallbackStart);
    final queryEnd =
        requestedRange?.endDateKey ??
        (requestedRange?.startDateKey != null
            ? dateKey(context.now)
            : fallbackEnd);
    final comparisonRange =
        requestedComparison?.previous?.range ??
        (requestedComparison != null
            ? BilingualParser.previousRange(requestedComparison.current.range)
            : null);
    final wantsPeriod = wantsQuery || wantsReport;
    final periodSection = wantsPeriod
        ? '\nRequested period: $queryStart..$queryEnd. Use these exact startDateKey and endDateKey values.'
              '${comparisonRange == null ? '' : '\nComparison period: ${comparisonRange.startDateKey}..${comparisonRange.endDateKey}. Set comparisonStartDateKey and comparisonEndDateKey to these values.'}'
        : '';
    final dateRule = wantsPeriod
        ? '- Query/report: startDateKey=$queryStart, endDateKey=$queryEnd; amount null; note "".'
        : '- Dates: YYYY-MM-DD; add dateKey defaults to $today.';
    String queryExample({required String utterance, required bool report}) {
      final type = report ? 'null' : '"$queryType"';
      final metric = report ? 'null' : '"sum"';
      final intent = report ? 'report' : 'aggregate';
      final comparisonFields = comparisonRange == null
          ? ''
          : report
          ? ',"comparisonStartDateKey":"${comparisonRange.startDateKey}","comparisonEndDateKey":"${comparisonRange.endDateKey}"'
          : ',"comparePreviousPeriod":true,"comparisonStartDateKey":"${comparisonRange.startDateKey}","comparisonEndDateKey":"${comparisonRange.endDateKey}"';
      return '"$utterance" => {"intent":"$intent","type":$type,"amount":null,"spaceId":"$activeSpaceId","accountId":null,"toAccountId":null,"categoryId":null,"dateKey":null,"note":"","metric":$metric,"groupBy":"none","startDateKey":"$queryStart","endDateKey":"$queryEnd"$comparisonFields,"latestOnly":false}';
    }

    final includeArabicExamples = input.isEmpty || hasArabic;
    final includeEnglishExamples = input.isEmpty || hasLatin;
    final includeTransferExamples =
        typeHint == null || typeHint == TxnType.transfer;
    final includeIncomeExamples =
        typeHint == null || typeHint == TxnType.income;
    final includeExpenseExamples =
        typeHint == null || typeHint == TxnType.expense;
    final examples = <String>[
      if (wantsReport) ...[
        if (includeArabicExamples)
          queryExample(utterance: 'تقرير الشهر ده', report: true),
        if (includeEnglishExamples)
          queryExample(
            utterance: 'give me a report for this month',
            report: true,
          ),
      ] else if (wantsQuery) ...[
        if (includeArabicExamples)
          queryExample(
            utterance: lastMonth
                ? 'صرفت كام الشهر اللي فات؟'
                : 'صرفت كام الشهر ده؟',
            report: false,
          ),
        if (includeEnglishExamples)
          queryExample(
            utterance: lastMonth
                ? 'how much did I spend last month?'
                : 'how much did I spend this month?',
            report: false,
          ),
      ] else ...[
        if (accounts.length > 1 &&
            includeTransferExamples &&
            includeArabicExamples)
          addExample(
            utterance: 'حوّل 300 جنيه من النقد إلى البنك',
            type: 'transfer',
            amount: 300,
            categoryId: null,
            toAccountId: exampleSecondAccountId,
            note: '',
          ),
        if (accounts.length > 1 &&
            includeTransferExamples &&
            includeEnglishExamples)
          addExample(
            utterance: 'transfer 300 from cash to bank',
            type: 'transfer',
            amount: 300,
            categoryId: null,
            toAccountId: exampleSecondAccountId,
            note: '',
          ),
        if (incomeCategories.isNotEmpty &&
            includeIncomeExamples &&
            includeArabicExamples)
          addExample(
            utterance: 'استلمت 5000 جنيه راتب اليوم',
            type: 'income',
            amount: 5000,
            categoryId: exampleIncomeCategoryId,
            toAccountId: null,
            note: 'راتب',
          ),
        if (incomeCategories.isNotEmpty &&
            includeIncomeExamples &&
            includeEnglishExamples)
          addExample(
            utterance: 'received 5000 salary today',
            type: 'income',
            amount: 5000,
            categoryId: exampleIncomeCategoryId,
            toAccountId: null,
            note: 'salary',
          ),
        if (expenseCategories.isNotEmpty &&
            includeExpenseExamples &&
            includeArabicExamples)
          addExample(
            utterance: 'أضف 250 جنيه غداء اليوم',
            type: 'expense',
            amount: 250,
            categoryId: exampleExpenseCategoryId,
            toAccountId: null,
            note: 'غداء',
          ),
        if (expenseCategories.isNotEmpty &&
            includeExpenseExamples &&
            includeEnglishExamples)
          addExample(
            utterance: 'spent 80 EGP on coffee today',
            type: 'expense',
            amount: 80,
            categoryId: exampleExpenseCategoryId,
            toAccountId: null,
            note: 'coffee',
          ),
      ],
    ];

    return '''
You are Fahim Afandi's offline finance command parser. Return JSON only.
Today: $today. Currency: ${context.currencyCode}. Active space: $activeSpaceId.
Spaces: ${spaces.map(spaceLine).join('; ')}
Accounts: ${accounts.map(accountLine).join('; ')}
$categorySection$likelySection$periodSection

Rules:
- add: type=expense|income|transfer; amount>0; spaceId and accountId required.
- Copy IDs exactly from the lists. Never invent IDs, use names as IDs, or output "string".
- note = the user's merchant/description as written; never "string".
$dateRule
- transfer: accountId=source, toAccountId=destination, must differ; categoryId and toAccountId are null otherwise.
- Comparison: comparePreviousPeriod=true compares with the previous equal period; compareSpaces=true only for personal vs business; optional comparisonStartDateKey/comparisonEndDateKey for a second explicit period.
- Report: optional accountId/categoryId/type filters and includeComparison/includeBudgets flags (default true).
- Use the active space unless the user names another space or the category belongs to another space.
- For queries/reports, set categoryId/accountId when the user names them; use the likely category when it fits.
- Unclear command: {"intent":"help"}.

Examples:
${examples.join('\n')}
''';
  }

  static TxnType? _typeHint(String? input) {
    if (input == null || input.trim().isEmpty) {
      return null;
    }
    final normalized = BilingualParser.normalize(input);

    if (_containsAny(normalized, const <String>[
      'transfer',
      'transferred',
      'moved',
      'حولت',
      'تحويل',
      'نقلت',
    ])) {
      return TxnType.transfer;
    }
    if (_containsAny(normalized, const <String>[
      'income',
      'salary',
      'earned',
      'received',
      'got paid',
      'deposit',
      'sales',
      'دخل',
      'راتب',
      'مرتب',
      'قبضت',
      'استلمت',
      'ايداع',
      'مبيعات',
    ])) {
      return TxnType.income;
    }
    if (_containsAny(normalized, const <String>[
      'expense',
      'spent',
      'spend',
      'paid',
      'bought',
      'صرفت',
      'دفعت',
      'اشتريت',
      'مصروف',
      'مصاريف',
    ])) {
      return TxnType.expense;
    }
    return null;
  }

  static bool _containsAny(String normalized, List<String> phrases) {
    for (final phrase in phrases) {
      if (RegExp(r'(?:^|\s)' + RegExp.escape(phrase) + r'(?:\s|[؟?.,!]|$)')
          .hasMatch(normalized)) {
        return true;
      }
    }
    return false;
  }

  static bool _looksLikeQuery(String normalized) {
    return _containsAny(normalized, const <String>[
      'how much',
      'how many',
      'total',
      'sum',
      'average',
      'breakdown',
      'compare',
      'spent',
      'spending',
      'expenses',
      'income',
      'earned',
      'balance',
      'show',
      'list',
      'transactions',
      'history',
      'كام',
      'كم',
      'إجمالي',
      'اجمالي',
      'متوسط',
      'مصاريف',
      'صرفت',
      'دخل',
      'قارن',
      'رصيد',
      'اعرض',
      'عرض',
      'معاملات',
      'حركة',
    ]);
  }

  static bool _looksLikeReport(String normalized) {
    return _containsAny(normalized, const <String>[
      'report',
      'summary',
      'statement',
      'overview',
      'تقرير',
      'ملخص',
      'كشف',
    ]);
  }

  static bool _mentionsLastMonth(String normalized) {
    return _containsAny(normalized, const <String>[
      'last month',
      'previous month',
      'الشهر اللي فات',
      'الشهر الماضي',
      'الشهر السابق',
    ]);
  }

  static Category? _likelyCategory(
    String input,
    List<Category> categories, {
    SpaceKind? activeSpaceKind,
  }) {
    if (input.isEmpty) {
      return null;
    }
    final matched = BuiltInFinancialNluEngine.matchCategory(
      input,
      categories.where((c) => !c.archived).toList(),
      spaceHint: activeSpaceKind,
    );
    if (matched == null) {
      return null;
    }
    if (activeSpaceKind != null && !matched.appliesTo(activeSpaceKind)) {
      return null;
    }
    return matched;
  }

  static AiParsedCommand? parseJsonResponse({
    required String jsonText,
    required String rawInput,
    required AiContext context,
    required String engineSource,
  }) {
    final map = _decodeJsonObject(jsonText);
    if (map == null) {
      return null;
    }

    final rawIntent = (map['intent'] ?? '').toString().trim().toLowerCase();
    final intent = switch (rawIntent) {
      'query' || 'search' => 'aggregate',
      'summary' || 'generate_report' => 'report',
      _ => rawIntent,
    };
    if (!const <String>{
      'add',
      'remove',
      'aggregate',
      'report',
      'help',
    }.contains(intent)) {
      return null;
    }

    final spaces = <String, Space>{
      for (final space in context.spaces)
        if (!space.archived) space.id: space,
    };
    final accounts = <String, Account>{
      for (final account in context.accounts)
        if (!account.archived) account.id: account,
    };
    final categories = <String, Category>{
      for (final category in context.categories)
        if (!category.archived) category.id: category,
    };

    final strictFilters = intent == 'add' || intent == 'remove';
    var space = _readId(
      map['spaceId'],
      spaces.keys.toSet(),
      allowAll: intent != 'add',
    );
    var account = _readId(map['accountId'], accounts.keys.toSet());
    var toAccount = _readId(map['toAccountId'], accounts.keys.toSet());
    var category = _readId(map['categoryId'], categories.keys.toSet());
    if (strictFilters) {
      if (!space.ok || !account.ok || !toAccount.ok || !category.ok) {
        return null;
      }
    } else {
      // A malformed optional filter (or hallucinated ID) should not lose an
      // otherwise usable query/report; drop the bad filter instead.
      if (!space.ok) space = (ok: true, value: null);
      if (!account.ok) account = (ok: true, value: null);
      if (!toAccount.ok) toAccount = (ok: true, value: null);
      if (!category.ok) category = (ok: true, value: null);
    }

    final date = _readDateKey(map['dateKey']);
    var start = _readDateKey(map['startDateKey']);
    var end = _readDateKey(map['endDateKey']);
    if ((intent == 'add' || intent == 'remove') && !date.ok) {
      return null;
    }
    if (strictFilters && (!start.ok || !end.ok)) {
      return null;
    }
    if (!strictFilters) {
      if (!start.ok) start = (ok: true, value: null);
      if (!end.ok) end = (ok: true, value: null);
    }
    if (start.value != null &&
        end.value != null &&
        start.value!.compareTo(end.value!) > 0) {
      if (strictFilters) {
        return null;
      }
      final swap = start.value;
      start = (ok: true, value: end.value);
      end = (ok: true, value: swap);
    }

    final type = _readType(map['type']);
    final amountMinor = _readAmountMinor(map['amount'], context.currencyCode);
    final note = _cleanNote(map['note']);
    final dateRange = _buildDateRange(start.value, end.value);
    var compareStart = _readDateKey(map['comparisonStartDateKey']);
    var compareEnd = _readDateKey(map['comparisonEndDateKey']);
    if (strictFilters && (!compareStart.ok || !compareEnd.ok)) {
      return null;
    }
    if (!strictFilters) {
      if (!compareStart.ok) compareStart = (ok: true, value: null);
      if (!compareEnd.ok) compareEnd = (ok: true, value: null);
    }
    final comparisonDateRange = _buildDateRange(
      compareStart.value,
      compareEnd.value,
    );

    switch (intent) {
      case 'add':
        if (type == null || amountMinor == null || amountMinor <= 0) {
          return null;
        }
        if (space.value == null || space.value == 'all') {
          return null;
        }
        final resolvedSpace = spaces[space.value]!;
        String? resolvedCategoryId;
        if (type == TxnType.transfer) {
          if (account.value == null ||
              toAccount.value == null ||
              account.value == toAccount.value ||
              category.value != null) {
            return null;
          }
        } else {
          if (account.value == null || toAccount.value != null) {
            return null;
          }
          final categoryId = category.value;
          if (categoryId != null) {
            final resolvedCategory = categories[categoryId]!;
            if (!_categoryMatchesType(resolvedCategory, type) ||
                !resolvedCategory.appliesTo(resolvedSpace.kind)) {
              return null;
            }
          }
          // Ground the category in the same bilingual synonym map as the
          // deterministic parser: a small model often confuses food categories.
          final groundedCategory = BuiltInFinancialNluEngine.matchCategory(
            rawInput,
            categories.values.toList(),
            typeHint: type,
            spaceHint: resolvedSpace.kind,
          );
          resolvedCategoryId =
              groundedCategory != null &&
                  groundedCategory.appliesTo(resolvedSpace.kind) &&
                  _categoryMatchesType(groundedCategory, type)
              ? groundedCategory.id
              : categoryId;
        }
        return AiAddCommand(
          draft: AiTransactionDraft(
            type: type,
            amountMinor: amountMinor,
            spaceId: space.value,
            accountId: account.value,
            toAccountId: type == TxnType.transfer ? toAccount.value : null,
            categoryId: resolvedCategoryId,
            dateKey: date.value ?? dateKey(context.now),
            note: note,
            confidence: 0.9,
          ),
          rawInput: rawInput,
          engineSource: engineSource,
        );

      case 'remove':
        if (category.value != null &&
            !_categoryMatchesType(categories[category.value]!, type)) {
          return null;
        }
        final singleDate = date.value;
        return AiRemoveCommand(
          filter: AiTransactionFilter(
            type: type,
            spaceId: space.value,
            accountId: account.value,
            categoryId: category.value,
            dateRange:
                dateRange ??
                (singleDate == null
                    ? null
                    : AiDateRange(
                        startDateKey: singleDate,
                        endDateKey: singleDate,
                        labelEn: singleDate,
                        labelAr: singleDate,
                      )),
            exactAmountMinor: amountMinor,
            noteQuery: note.isEmpty ? null : note,
            latestOnly: map['latestOnly'] == true,
          ),
          rawInput: rawInput,
          engineSource: engineSource,
        );

      case 'aggregate':
        if (category.value != null &&
            !_categoryMatchesType(categories[category.value]!, type)) {
          return null;
        }
        return AiAggregateCommand(
          metric: _readMetric(map['metric']),
          groupBy: _readGroupBy(map['groupBy']),
          comparePreviousPeriod:
              map['comparePreviousPeriod'] == true ||
              comparisonDateRange != null,
          compareSpaces: map['compareSpaces'] == true,
          comparisonDateRange: comparisonDateRange,
          filter: AiTransactionFilter(
            type: type,
            spaceId: space.value ?? context.activeSpaceId,
            accountId: account.value,
            categoryId: category.value,
            dateRange:
                dateRange ?? BilingualParser.defaultMonthRange(context.now),
          ),
          rawInput: rawInput,
          engineSource: engineSource,
        );

      case 'report':
        if (category.value != null &&
            !_categoryMatchesType(categories[category.value]!, type)) {
          return null;
        }
        return AiReportCommand(
          spaceId: space.value ?? context.activeSpaceId,
          dateRange:
              dateRange ?? BilingualParser.defaultMonthRange(context.now),
          comparisonDateRange: comparisonDateRange,
          accountId: account.value,
          categoryId: category.value,
          type: type,
          includeComparison: map['includeComparison'] != false,
          includeBudgets: map['includeBudgets'] != false,
          rawInput: rawInput,
          engineSource: engineSource,
        );

      case 'help':
        return AiHelpCommand(rawInput: rawInput, engineSource: engineSource);
    }
    return null;
  }

  static AiDateRange? _buildDateRange(String? start, String? end) {
    if (start == null && end == null) {
      return null;
    }
    return AiDateRange(
      startDateKey: start,
      endDateKey: end,
      labelEn: '${start ?? '...'} → ${end ?? '...'}',
      labelAr: '${start ?? '...'} ← ${end ?? '...'}',
    );
  }

  static Map<String, dynamic>? _decodeJsonObject(String jsonText) {
    var cleaned = jsonText
        .trim()
        .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
        .replaceAll(RegExp(r'```\s*$', multiLine: true), '')
        .trim();
    if (!cleaned.startsWith('{')) {
      final first = cleaned.indexOf('{');
      final last = cleaned.lastIndexOf('}');
      if (first >= 0 && last > first) {
        cleaned = cleaned.substring(first, last + 1);
      }
    }
    final candidates = <String>[
      cleaned,
      cleaned.replaceAllMapped(
        RegExp(r',\s*([}\]])'),
        (match) => match.group(1)!,
      ),
    ];
    for (final candidate in candidates) {
      try {
        final decoded = jsonDecode(candidate);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        // Try the next repair candidate.
      }
    }
    return null;
  }

  static ({bool ok, String? value}) _readId(
    Object? raw,
    Set<String> valid, {
    bool allowAll = false,
  }) {
    if (raw == null) {
      return (ok: true, value: null);
    }
    final text = raw.toString().trim();
    if (text.isEmpty) {
      return (ok: true, value: null);
    }
    final lower = text.toLowerCase();
    if (lower == 'null' || lower == 'none') {
      return (ok: true, value: null);
    }
    if (_placeholderIds.contains(lower)) {
      return (ok: false, value: null);
    }
    if (allowAll && lower == 'all') {
      return (ok: true, value: 'all');
    }
    if (!valid.contains(text)) {
      return (ok: false, value: null);
    }
    return (ok: true, value: text);
  }

  static ({bool ok, String? value}) _readDateKey(Object? raw) {
    if (raw == null) {
      return (ok: true, value: null);
    }
    final text = raw.toString().trim();
    if (text.isEmpty || text.toLowerCase() == 'null') {
      return (ok: true, value: null);
    }
    final match = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})')
        .firstMatch(text);
    if (match == null) {
      return (ok: false, value: null);
    }
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return (ok: false, value: null);
    }
    final normalized =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
    return (ok: true, value: normalized);
  }

  static int? _readAmountMinor(Object? raw, String currencyCode) {
    if (raw == null) {
      return null;
    }
    if (raw is num) {
      if (!raw.isFinite || raw <= 0) {
        return null;
      }
      final parsed = parseMoneyToMinor(raw.toString(), currencyCode);
      return parsed != null && parsed > 0 ? parsed : null;
    }
    if (raw is String) {
      final text = raw.trim();
      if (text.isEmpty || _placeholderIds.contains(text.toLowerCase())) {
        return null;
      }
      final parsed = parseMoneyToMinor(text, currencyCode);
      return parsed != null && parsed > 0 ? parsed : null;
    }
    return null;
  }

  static TxnType? _readType(Object? raw) {
    return switch (raw?.toString().trim().toLowerCase()) {
      'income' || 'revenue' || 'earning' => TxnType.income,
      'expense' || 'spending' || 'spend' => TxnType.expense,
      'transfer' || 'move' || 'movement' => TxnType.transfer,
      _ => null,
    };
  }

  static AiAggregateMetric _readMetric(Object? raw) {
    return switch (raw?.toString().trim().toLowerCase()) {
      'count' || 'number' => AiAggregateMetric.count,
      'average' || 'avg' || 'mean' => AiAggregateMetric.average,
      'max' || 'highest' || 'largest' => AiAggregateMetric.max,
      'min' || 'lowest' || 'smallest' => AiAggregateMetric.min,
      'net' => AiAggregateMetric.net,
      'balance' || 'balances' => AiAggregateMetric.balance,
      'compare' || 'comparison' => AiAggregateMetric.compare,
      'list' || 'transactions' || 'search' => AiAggregateMetric.list,
      _ => AiAggregateMetric.sum,
    };
  }

  static AiGroupBy _readGroupBy(Object? raw) {
    return switch (raw?.toString().trim().toLowerCase()) {
      'category' => AiGroupBy.category,
      'space' => AiGroupBy.space,
      'account' => AiGroupBy.account,
      'month' => AiGroupBy.month,
      'day' => AiGroupBy.day,
      _ => AiGroupBy.none,
    };
  }

  static bool _categoryMatchesType(Category category, TxnType? type) {
    if (type == null || type == TxnType.transfer) {
      return true;
    }
    return type == TxnType.income
        ? category.kind == CategoryKind.income
        : category.kind == CategoryKind.expense;
  }

  static String _cleanNote(Object? raw) {
    final text = (raw ?? '').toString().trim();
    if (text.isEmpty || _placeholderIds.contains(text.toLowerCase())) {
      return '';
    }
    return text;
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
  }) : _nlu = nluEngine ?? const BuiltInFinancialNluEngine(),
       _llm = llmRuntime ?? const UnconfiguredLocalLlmRuntime();

  final BuiltInFinancialNluEngine _nlu;
  final LocalLlmRuntime _llm;
  final AiEngineMode mode;

  @override
  String get id => mode == AiEngineMode.hybridLocalLlm && _llm.isReady
      ? 'hybrid_local_llm'
      : _nlu.id;

  @override
  String get displayNameEn =>
      mode == AiEngineMode.hybridLocalLlm && _llm.isReady
      ? 'Hybrid (NLU + Local LLM)'
      : _nlu.displayNameEn;

  @override
  String get displayNameAr =>
      mode == AiEngineMode.hybridLocalLlm && _llm.isReady
      ? 'هجين (محرك مدمج + نموذج محلي)'
      : _nlu.displayNameAr;

  @override
  Future<AiParsedCommand> parse({
    required String input,
    required AiContext context,
  }) async {
    final nluResult = await _nlu.parse(input: input, context: context);

    final nluIsQuery =
        nluResult is AiAggregateCommand || nluResult is AiReportCommand;
    final shouldEscalate =
        mode == AiEngineMode.hybridLocalLlm &&
        _llm.isReady &&
        (nluResult is AiUnknownCommand ||
            nluIsQuery ||
            (nluResult is AiAddCommand && nluResult.draft.confidence < 0.7));

    if (!shouldEscalate) {
      return nluResult;
    }

    final jsonOutput = await _llm.completeJson(
      systemPrompt: LocalLlmSchema.buildSystemPrompt(context, userInput: input),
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
    if (llmParsed == null) {
      return nluResult;
    }
    if (nluResult is AiAddCommand) {
      return llmParsed is AiAddCommand ? llmParsed : nluResult;
    }
    if (nluIsQuery) {
      if (nluResult is AiAggregateCommand && llmParsed is AiAggregateCommand) {
        return _mergeAggregate(nluResult, llmParsed, input, context);
      }
      if (nluResult is AiReportCommand && llmParsed is AiReportCommand) {
        return _mergeReport(nluResult, llmParsed, input, context);
      }
      return llmParsed is AiAggregateCommand || llmParsed is AiReportCommand
          ? llmParsed
          : nluResult;
    }
    return llmParsed;
  }

  /// Keeps deterministic dates and filters from the NLU while taking the
  /// richer metric/intent understanding from the LLM. This way a partially
  /// malformed model response still queries the database with the period and
  /// filters the user actually asked for.
  static ({AiDateRange? current, AiDateRange? previous}) _deterministicRanges(
    String input,
    DateTime now,
  ) {
    final comparison = BilingualParser.extractComparisonRanges(input, now);
    final current =
        comparison?.current.range ??
        BilingualParser.extractDateRange(input, now)?.range;
    final previous =
        comparison?.previous?.range ??
        (comparison != null && current != null
            ? BilingualParser.previousRange(current)
            : null);
    return (current: current, previous: previous);
  }

  static AiAggregateCommand _mergeAggregate(
    AiAggregateCommand nlu,
    AiAggregateCommand llm,
    String input,
    AiContext context,
  ) {
    final ranges = _deterministicRanges(input, context.now);
    final compareSpaces = nlu.compareSpaces || llm.compareSpaces;
    final nluSpace = nlu.filter.spaceId;
    final useNluSpace =
        nluSpace != null &&
        (compareSpaces || nluSpace != context.activeSpaceId);
    return AiAggregateCommand(
      metric: nlu.metric != AiAggregateMetric.sum ? nlu.metric : llm.metric,
      groupBy: nlu.groupBy != AiGroupBy.none ? nlu.groupBy : llm.groupBy,
      comparePreviousPeriod:
          nlu.comparePreviousPeriod ||
          llm.comparePreviousPeriod ||
          ranges.previous != null ||
          llm.comparisonDateRange != null,
      compareSpaces: compareSpaces,
      comparisonDateRange:
          ranges.previous ?? llm.comparisonDateRange ?? nlu.comparisonDateRange,
      filter: AiTransactionFilter(
        type: nlu.filter.type ?? llm.filter.type,
        spaceId: compareSpaces
            ? 'all'
            : (useNluSpace
                  ? nluSpace
                  : (llm.filter.spaceId ?? nlu.filter.spaceId)),
        categoryId: nlu.filter.categoryId ?? llm.filter.categoryId,
        accountId: nlu.filter.accountId ?? llm.filter.accountId,
        dateRange:
            ranges.current ?? llm.filter.dateRange ?? nlu.filter.dateRange,
        noteQuery: nlu.filter.noteQuery ?? llm.filter.noteQuery,
      ),
      rawInput: input,
      engineSource: llm.engineSource,
    );
  }

  static AiReportCommand _mergeReport(
    AiReportCommand nlu,
    AiReportCommand llm,
    String input,
    AiContext context,
  ) {
    final ranges = _deterministicRanges(input, context.now);
    final nluSpace = nlu.spaceId;
    final useNluSpace =
        nluSpace != null &&
        (nluSpace == 'all' || nluSpace != context.activeSpaceId);
    return AiReportCommand(
      spaceId: useNluSpace ? nluSpace : (llm.spaceId ?? nlu.spaceId),
      dateRange: ranges.current ?? llm.dateRange ?? nlu.dateRange,
      comparisonDateRange:
          ranges.previous ?? llm.comparisonDateRange ?? nlu.comparisonDateRange,
      accountId: nlu.accountId ?? llm.accountId,
      categoryId: nlu.categoryId ?? llm.categoryId,
      type: nlu.type ?? llm.type,
      includeComparison: nlu.includeComparison && llm.includeComparison,
      includeBudgets: nlu.includeBudgets && llm.includeBudgets,
      rawInput: input,
      engineSource: llm.engineSource,
    );
  }
}
