import '../models/account.dart';
import '../models/category.dart';
import '../models/enums.dart';
import '../models/space.dart';
import '../utils/date_utils.dart';
import 'ai_models.dart';
import 'bilingual_parser.dart';
import 'local_ai_engine.dart';

/// Deterministic, zero-dependency, 100% offline bilingual (Arabic + English)
/// NLU engine for personal & business financial commands.
class BuiltInFinancialNluEngine implements LocalAiEngine {
  const BuiltInFinancialNluEngine();

  @override
  String get id => 'built_in_nlu';

  @override
  String get displayNameEn => 'Built-in Financial NLU';

  @override
  String get displayNameAr => 'محرك الفهم المالي المدمج';

  @override
  Future<AiParsedCommand> parse({
    required String input,
    required AiContext context,
  }) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      return AiUnknownCommand(
        rawInput: input,
        engineSource: id,
        reasonEn: 'Say or type a command such as "Spent 50 on coffee" or "How much did I spend this month?".',
        reasonAr:
            'قل أو اكتب أمراً مثل "صرفت 50 على قهوة" أو "صرفت كام الشهر ده؟".',
      );
    }

    final normalized = BilingualParser.normalize(trimmed);

    if (_isHelpIntent(normalized)) {
      return AiHelpCommand(rawInput: trimmed, engineSource: id);
    }

    if (_isRemoveIntent(normalized)) {
      return _parseRemove(trimmed, normalized, context);
    }

    if (_isReportIntent(normalized)) {
      return _parseReport(trimmed, normalized, context);
    }

    final amount = BilingualParser.extractAmount(
      trimmed,
      currencyCode: context.currencyCode,
    );
    if (_isAggregateIntent(normalized) ||
        (amount == null && _looksLikeBareAggregateQuery(normalized)) ||
        (amount != null &&
            _looksLikeBareAggregateQuery(normalized) &&
            _looksLikeQueryNotAdd(normalized, trimmed, context))) {
      return _parseAggregate(trimmed, normalized, context);
    }
    if (_isAddIntent(normalized) || amount != null) {
      return _parseAdd(trimmed, normalized, context, amount);
    }

    return AiUnknownCommand(
      rawInput: trimmed,
      engineSource: id,
      reasonEn: 'I could not map that to an add, remove, aggregate, or report command. Try including an amount to log, "delete last", "total spent", or "report".',
      reasonAr: 'لم أتمكن من ربط الأمر بإضافة أو حذف أو استعلام أو تقرير. جرّب ذكر مبلغ للتسجيل، أو "احذف آخر معاملة"، أو "إجمالي المصروفات"، أو "تقرير".',
    );
  }

  bool _isHelpIntent(String normalized) {
    return _matchesAnyPhrase(normalized, const <String>[
      'help',
      'what can you do',
      'how does this work',
      'examples',
      'commands',
      'مساعده',
      'ساعدني',
      'تقدر تعمل ايه',
      'ماذا يمكنك',
      'امثله',
      'الاوامر',
    ]);
  }

  bool _isRemoveIntent(String normalized) {
    return _matchesAnyPhrase(normalized, const <String>[
      'delete',
      'remove',
      'erase',
      'undo',
      'cancel last',
      'drop transaction',
      'احذف',
      'حذف',
      'امسح',
      'مسح',
      'الغي',
      'الغاء',
      'شيل',
    ]);
  }

  bool _isReportIntent(String normalized) {
    return _matchesAnyPhrase(normalized, const <String>[
      'report',
      'statement',
      'financial summary',
      'monthly overview',
      'breakdown report',
      'تقرير',
      'تقارير',
      'كشف حساب',
      'ملخص مالي',
      'تحليل مالي',
    ]);
  }

  bool _isAggregateIntent(String normalized) {
    if (_matchesAnyPhrase(normalized, const <String>[
      'how much',
      'how many',
      'total',
      'sum',
      'average',
      'avg',
      'count',
      'highest',
      'biggest',
      'largest',
      'max',
      'lowest',
      'smallest',
      'min',
      'balance',
      'net',
      'profit',
      'compare',
      'comparison',
      'vs',
      'show me',
      'show',
      'list',
      'find',
      'search',
      'what did i spend',
      'what did i earn',
      'how much left',
      'كم',
      'كام',
      'اجمالي',
      'مجموع',
      'متوسط',
      'عدد',
      'اعلي',
      'اكبر',
      'اقل',
      'اصغر',
      'رصيد',
      'ارصده',
      'صافي',
      'قارن',
      'مقارنه',
      'وريني',
      'اعرض',
      'اظهر',
      'ابحث',
      'توزيع',
    ])) {
      return true;
    }
    return normalized.endsWith('?') || normalized.endsWith('؟');
  }

  bool _looksLikeQueryNotAdd(
    String normalized,
    String rawInput,
    AiContext context,
  ) {
    final strongQuery = _matchesAnyPhrase(normalized, const <String>[
      'how much',
      'how many',
      'what did i spend',
      'what did i earn',
      'total',
      'sum',
      'average',
      'avg',
      'count',
      'breakdown',
      'compare',
      'show',
      'list',
      'find',
      'search',
      'highest',
      'lowest',
      'top',
      'over',
      'above',
      'under',
      'below',
      'more than',
      'less than',
      'between',
      'فوق',
      'اكتر من',
      'اكثر من',
      'اقل من',
      'تحت',
      'قارن',
      'اعرض',
      'عرض',
      'وريني',
      'اجمالي',
      'متوسط',
      'حسب',
      'لكل',
    ]);
    if (strongQuery) {
      return true;
    }
    if (_isAddIntent(normalized)) {
      return false;
    }
    return BilingualParser.extractDateRange(rawInput, context.now) != null ||
        BilingualParser.extractAmountBounds(
              rawInput,
              currencyCode: context.currencyCode,
            ) !=
            null;
  }

  bool _looksLikeBareAggregateQuery(String normalized) {
    return _matchesAnyPhrase(normalized, const <String>[
      'expense',
      'expenses',
      'spending',
      'income',
      'earnings',
      'revenue',
      'sales',
      'transaction',
      'transactions',
      'balance',
      'balances',
      'مصروف',
      'مصروفات',
      'مصاريف',
      'دخل',
      'ايراد',
      'ايرادات',
      'مبيعات',
      'معامله',
      'معاملات',
      'رصيد',
      'ارصده',
      'حركه',
    ]);
  }

  bool _isAddIntent(String normalized) {
    return _matchesAnyPhrase(normalized, const <String>[
      'add',
      'log',
      'record',
      'create',
      'spent',
      'spend',
      'paid',
      'pay',
      'bought',
      'buy',
      'purchased',
      'received',
      'earned',
      'got paid',
      'transfer',
      'transferred',
      'moved',
      'move money',
      'owner draw',
      'اضف',
      'ضيف',
      'سجل',
      'تسجيل',
      'صرفت',
      'صرف',
      'دفعت',
      'دفع',
      'اشتريت',
      'شراء',
      'قبضت',
      'استلمت',
      'جالي',
      'كسبت',
      'بعت',
      'حولت',
      'تحويل',
      'نقلت',
      'سحبت',
      'ايداع',
    ]);
  }

  AiParsedCommand _parseAdd(
    String rawInput,
    String normalized,
    AiContext context,
    ExtractedAmount? amount,
  ) {
    final type = _detectAddType(normalized);
    final extractedDate = BilingualParser.extractSingleDate(
      rawInput,
      context.now,
    );
    final resolvedDateKey = extractedDate?.dateKey ?? dateKey(context.now);

    String? accountId;
    String? toAccountId;
    if (type == TxnType.transfer) {
      final pair = _resolveTransferAccounts(normalized, context.accounts);
      accountId = pair.fromId;
      toAccountId = pair.toId;
    } else {
      accountId =
          _resolveAccount(normalized, context.accounts)?.id ??
          (context.accounts.isNotEmpty ? context.accounts.first.id : null);
    }

    var spaceId = _resolveExplicitSpace(normalized, context.spaces)?.id;
    Category? matchedCategory;
    if (type != TxnType.transfer) {
      matchedCategory = _resolveCategory(
        normalized,
        context.categories,
        typeHint: type,
        spaceHint: spaceId == null
            ? null
            : context.spaces.where((s) => s.id == spaceId).firstOrNull?.kind,
      );
    }

    // Infer space from matched category scope when user didn't mention space.
    if (spaceId == null && matchedCategory != null) {
      if (matchedCategory.scope == CategoryScope.business) {
        spaceId = context.spaces
            .where((s) => s.kind == SpaceKind.business)
            .firstOrNull
            ?.id;
      } else if (matchedCategory.scope == CategoryScope.personal) {
        spaceId = context.spaces
            .where((s) => s.kind == SpaceKind.personal)
            .firstOrNull
            ?.id;
      }
    }

    spaceId ??= context.activeSpaceId == 'all'
        ? (context.spaces.isNotEmpty
              ? context.spaces.first.id
              : 'space_personal')
        : context.activeSpaceId;

    // Re-check category alignment if space was resolved after category.
    final resolvedSpace = context.spaces
        .where((s) => s.id == spaceId)
        .firstOrNull;
    if (matchedCategory != null &&
        resolvedSpace != null &&
        !matchedCategory.appliesTo(resolvedSpace.kind)) {
      final better = _resolveCategory(
        normalized,
        context.categories,
        typeHint: type,
        spaceHint: resolvedSpace.kind,
      );
      if (better != null && better.appliesTo(resolvedSpace.kind)) {
        matchedCategory = better;
      }
    }

    final note = _extractCleanNote(
      rawInput,
      amountMatched: amount?.matchedText,
      dateMatched: extractedDate?.matchedText,
      matchedCategory: matchedCategory,
      accounts: context.accounts,
      spaces: context.spaces,
    );

    final confidence = amount != null ? 0.92 : 0.55;

    return AiAddCommand(
      draft: AiTransactionDraft(
        type: type,
        amountMinor: amount?.amountMinor,
        spaceId: spaceId,
        accountId: accountId,
        toAccountId: toAccountId,
        categoryId: matchedCategory?.id,
        dateKey: resolvedDateKey,
        note: note,
        confidence: confidence,
      ),
      rawInput: rawInput,
      engineSource: id,
    );
  }

  AiParsedCommand _parseRemove(
    String rawInput,
    String normalized,
    AiContext context,
  ) {
    final amount = BilingualParser.extractAmount(
      rawInput,
      currencyCode: context.currencyCode,
    );
    final type = _detectFilterType(normalized);
    final space = _resolveExplicitSpace(normalized, context.spaces);
    final account = _resolveAccount(normalized, context.accounts);
    final category = _resolveCategory(
      normalized,
      context.categories,
      typeHint: type,
      spaceHint: space?.kind,
    );
    final dateRange = BilingualParser.extractDateRange(rawInput, context.now);
    final singleDate = dateRange == null
        ? BilingualParser.extractSingleDate(rawInput, context.now)
        : null;

    final effectiveRange =
        dateRange?.range ??
        (singleDate == null
            ? null
            : AiDateRange(
                startDateKey: singleDate.dateKey,
                endDateKey: singleDate.dateKey,
                labelEn: singleDate.dateKey,
                labelAr: singleDate.dateKey,
              ));

    final latestOnly = _matchesAnyPhrase(normalized, const <String>[
      'last',
      'latest',
      'recent',
      'اخر',
      'اخير',
      'الاخيره',
      'الاخير',
    ]);

    final noteQuery = _extractFilterKeyword(
      rawInput,
      amountMatched: amount?.matchedText,
      dateMatched: dateRange?.matchedText ?? singleDate?.matchedText,
      matchedCategory: category,
      accounts: context.accounts,
      spaces: context.spaces,
    );

    return AiRemoveCommand(
      filter: AiTransactionFilter(
        type: type,
        spaceId:
            space?.id ??
            (context.activeSpaceId == 'all' ? null : context.activeSpaceId),
        categoryId: category?.id,
        accountId: account?.id,
        dateRange: effectiveRange,
        exactAmountMinor: amount?.amountMinor,
        noteQuery: noteQuery.isEmpty ? null : noteQuery,
        latestOnly:
            latestOnly ||
            (amount == null &&
                category == null &&
                noteQuery.isEmpty &&
                effectiveRange == null),
      ),
      rawInput: rawInput,
      engineSource: id,
    );
  }

  AiParsedCommand _parseAggregate(
    String rawInput,
    String normalized,
    AiContext context,
  ) {
    final metric = _detectMetric(normalized);
    var type = _detectFilterType(normalized);
    final explicitAllSpaces = _mentionsAllSpaces(normalized);
    final explicitSpace = _resolveExplicitSpace(normalized, context.spaces);

    final compareSpaces = _matchesAnyPhrase(normalized, const <String>[
      'personal vs business',
      'business vs personal',
      'compare spaces',
      'compare personal',
      'between personal and business',
      'personal and business',
      'both spaces',
      'الشخصي والعمل',
      'الشخصي مقابل العمل',
      'قارن المساحات',
      'بين الشخصي والعمل',
      'كل المساحات',
    ]);

    final comparison = BilingualParser.extractComparisonRanges(
      rawInput,
      context.now,
    );
    final comparePrevious =
        comparison != null ||
        _matchesAnyPhrase(normalized, const <String>[
          'vs last month',
          'compared to last month',
          'month over month',
          'مقارنه بالشهر الماضي',
          'عن الشهر اللي فات',
          'مقارنه بالشهر السابق',
        ]);

    final groupBy = _detectGroupBy(normalized);

    final dateRange =
        comparison?.current ??
        BilingualParser.extractDateRange(rawInput, context.now);
    final effectiveRange =
        dateRange?.range ??
        (metric == AiAggregateMetric.balance
            ? const AiDateRange(
                labelEn: 'All time',
                labelAr: 'كل الوقت',
                periodCode: 'all_time',
              )
            : null);

    final account = _resolveAccount(normalized, context.accounts);
    final category = _resolveCategory(
      normalized,
      context.categories,
      typeHint: type,
      spaceHint: explicitSpace?.kind,
    );

    if (type == null && category != null) {
      type = category.kind == CategoryKind.income
          ? TxnType.income
          : TxnType.expense;
    }

    // Default "how much did I spend" to expense if type still null & sum/avg/max/min
    if (type == null &&
        _matchesAnyPhrase(normalized, const <String>[
          'spend',
          'spent',
          'spending',
          'expense',
          'expenses',
          'cost',
          'صرفت',
          'مصروف',
          'مصروفات',
          'انفاق',
          'دفعت',
        ])) {
      type = TxnType.expense;
    } else if (type == null &&
        _matchesAnyPhrase(normalized, const <String>[
          'earn',
          'earned',
          'income',
          'made',
          'revenue',
          'sales',
          'دخل',
          'ايراد',
          'مبيعات',
          'ربحت',
          'كسبت',
        ])) {
      type = TxnType.income;
    }

    String? spaceId;
    if (compareSpaces || explicitAllSpaces) {
      spaceId = 'all';
    } else if (explicitSpace != null) {
      spaceId = explicitSpace.id;
    } else if (category != null) {
      if (category.scope == CategoryScope.business) {
        spaceId = context.spaces
            .where((s) => s.kind == SpaceKind.business)
            .firstOrNull
            ?.id;
      } else if (category.scope == CategoryScope.personal) {
        spaceId = context.spaces
            .where((s) => s.kind == SpaceKind.personal)
            .firstOrNull
            ?.id;
      } else {
        spaceId = context.activeSpaceId;
      }
    } else {
      spaceId = context.activeSpaceId;
    }

    final noteQuery = metric == AiAggregateMetric.list
        ? _extractFilterKeyword(
            rawInput,
            dateMatched: dateRange?.matchedText,
            matchedCategory: category,
            accounts: context.accounts,
            spaces: context.spaces,
          )
        : '';

    final bounds = BilingualParser.extractAmountBounds(
      rawInput,
      currencyCode: context.currencyCode,
    );
    return AiAggregateCommand(
      metric: metric,
      groupBy: groupBy,
      comparePreviousPeriod: comparePrevious,
      compareSpaces: compareSpaces,
      comparisonDateRange: comparison?.previous?.range,
      filter: AiTransactionFilter(
        type: type,
        spaceId: spaceId,
        categoryId: category?.id,
        accountId: account?.id,
        dateRange: effectiveRange,
        minAmountMinor: bounds?.minMinor,
        maxAmountMinor: bounds?.maxMinor,
        noteQuery: noteQuery.isEmpty ? null : noteQuery,
      ),
      rawInput: rawInput,
      engineSource: id,
    );
  }

  AiParsedCommand _parseReport(
    String rawInput,
    String normalized,
    AiContext context,
  ) {
    final explicitAll = _mentionsAllSpaces(normalized);
    final explicitSpace = _resolveExplicitSpace(normalized, context.spaces);
    final compareSpaces = _matchesAnyPhrase(normalized, const <String>[
      'personal vs business',
      'business vs personal',
      'both spaces',
      'personal and business',
      'الشخصي والعمل',
      'بين الشخصي والعمل',
      'كل المساحات',
    ]);

    final type = _detectFilterType(normalized);
    final account = _resolveAccount(normalized, context.accounts);
    final category = _resolveCategory(
      normalized,
      context.categories,
      typeHint: type,
      spaceHint: explicitSpace?.kind,
    );

    final comparison = BilingualParser.extractComparisonRanges(
      rawInput,
      context.now,
    );
    final dateRange =
        comparison?.current ??
        BilingualParser.extractDateRange(rawInput, context.now);
    final effectiveRange = dateRange?.range;
    final groupBy = _detectGroupBy(normalized);

    final includeComparison =
        comparison != null ||
        !_matchesAnyPhrase(normalized, const <String>[
          'without comparison',
          'no comparison',
          'بدون مقارنه',
          'بدون مقارنة',
        ]);
    final includeBudgets = !_matchesAnyPhrase(normalized, const <String>[
      'without budgets',
      'no budgets',
      'no budget',
      'بدون ميزانيات',
      'بدون ميزانيه',
      'بدون ميزانية',
    ]);

    String? categorySpaceId() {
      if (category?.scope == CategoryScope.business) {
        return context.spaces
            .where((s) => s.kind == SpaceKind.business)
            .firstOrNull
            ?.id;
      }
      if (category?.scope == CategoryScope.personal) {
        return context.spaces
            .where((s) => s.kind == SpaceKind.personal)
            .firstOrNull
            ?.id;
      }
      return null;
    }

    final spaceId = (compareSpaces || explicitAll)
        ? 'all'
        : (explicitSpace?.id ?? categorySpaceId() ?? context.activeSpaceId);

    final bounds = BilingualParser.extractAmountBounds(
      rawInput,
      currencyCode: context.currencyCode,
    );
    return AiReportCommand(
      spaceId: spaceId,
      dateRange: effectiveRange,
      comparisonDateRange: comparison?.previous?.range,
      accountId: account?.id,
      categoryId: category?.id,
      type: type,
      minAmountMinor: bounds?.minMinor,
      maxAmountMinor: bounds?.maxMinor,
      groupBy: groupBy,
      includeComparison: includeComparison,
      includeBudgets: includeBudgets,
      rawInput: rawInput,
      engineSource: id,
    );
  }

  TxnType _detectAddType(String normalized) {
    if (_matchesAnyPhrase(normalized, const <String>[
      'transfer',
      'transferred',
      'owner draw',
      'move money',
      'moved',
      'تحويل',
      'حولت',
      'حول',
      'نقلت',
      'سحب مالك',
    ])) {
      return TxnType.transfer;
    }

    if (_matchesAnyPhrase(normalized, const <String>[
      'income',
      'salary',
      'earned',
      'received',
      'got paid',
      'sold',
      'sales',
      'revenue',
      'deposit',
      'freelance',
      'دخل',
      'ايراد',
      'راتب',
      'مرتب',
      'قبضت',
      'استلمت',
      'جالي',
      'كسبت',
      'مبيعات',
      'بعت',
      'ايداع',
    ])) {
      return TxnType.income;
    }

    return TxnType.expense;
  }

  TxnType? _detectFilterType(String normalized) {
    if (_matchesAnyPhrase(normalized, const <String>[
      'transfer',
      'transfers',
      'تحويل',
      'تحويلات',
    ])) {
      return TxnType.transfer;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'income',
      'earned',
      'earnings',
      'salary',
      'revenue',
      'sales',
      'دخل',
      'ايراد',
      'ايرادات',
      'مبيعات',
      'مرتب',
      'راتب',
    ])) {
      return TxnType.income;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'expense',
      'expenses',
      'spent',
      'spend',
      'spending',
      'paid',
      'مصروف',
      'مصروفات',
      'مصاريف',
      'صرفت',
      'انفاق',
      'دفعت',
    ])) {
      return TxnType.expense;
    }
    return null;
  }

  AiAggregateMetric _detectMetric(String normalized) {
    if (_matchesAnyPhrase(normalized, const <String>[
      'balance',
      'balances',
      'how much money do i have',
      'رصيد',
      'ارصده',
      'معايا كام',
      'في حساباتي',
    ])) {
      return AiAggregateMetric.balance;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'compare',
      'comparison',
      'vs',
      'قارن',
      'مقارنه',
      'مقابل',
    ])) {
      return AiAggregateMetric.compare;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'net',
      'profit',
      'surplus',
      'savings',
      'صافي',
      'ربح',
      'ارباح',
    ])) {
      return AiAggregateMetric.net;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'average',
      'avg',
      'mean',
      'متوسط',
      'معدل',
    ])) {
      return AiAggregateMetric.average;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'how many',
      'count',
      'number of',
      'عدد',
      'كم مره',
      'كام مره',
      'كم معامله',
      'كام معامله',
    ])) {
      return AiAggregateMetric.count;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'highest',
      'biggest',
      'largest',
      'max',
      'maximum',
      'top',
      'اعلي',
      'اكبر',
      'اغلي',
    ])) {
      return AiAggregateMetric.max;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'lowest',
      'smallest',
      'min',
      'minimum',
      'cheapest',
      'اقل',
      'اصغر',
      'ارخص',
    ])) {
      return AiAggregateMetric.min;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
          'list',
          'show me',
          'show',
          'find',
          'search',
          'transactions',
          'معاملات',
          'وريني',
          'اعرض',
          'عرض',
          'اظهر',
          'ابحث',
          'قائمه',
        ]) &&
        !_matchesAnyPhrase(normalized, const <String>[
          'total',
          'sum',
          'how much',
          'كم',
          'كام',
          'اجمالي',
          'مجموع',
        ])) {
      return AiAggregateMetric.list;
    }
    return AiAggregateMetric.sum;
  }

  AiGroupBy _detectGroupBy(String normalized) {
    if (_matchesAnyPhrase(normalized, const <String>[
      'by category',
      'per category',
      'each category',
      'حسب الفئه',
      'لكل فئه',
      'بالفئات',
      'توزيع',
    ])) {
      return AiGroupBy.category;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'by space',
      'per space',
      'personal vs business',
      'حسب المساحه',
      'الشخصي والعمل',
    ])) {
      return AiGroupBy.space;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'by account',
      'per account',
      'حسب الحساب',
      'لكل حساب',
    ])) {
      return AiGroupBy.account;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'by year',
      'per year',
      'yearly breakdown',
      'yearly report',
      'حسب السنه',
      'لكل سنه',
      'سنويا',
    ])) {
      return AiGroupBy.year;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'by quarter',
      'per quarter',
      'quarterly breakdown',
      'quarterly report',
      'حسب الربع',
      'لكل ربع',
      'ربع سنوي',
    ])) {
      return AiGroupBy.quarter;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'by month',
      'monthly',
      'per month',
      'حسب الشهر',
      'لكل شهر',
      'شهريا',
    ])) {
      return AiGroupBy.month;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'by week',
      'per week',
      'weekly breakdown',
      'weekly report',
      'حسب الاسبوع',
      'لكل اسبوع',
      'اسبوعيا',
    ])) {
      return AiGroupBy.week;
    }
    if (_matchesAnyPhrase(normalized, const <String>[
      'by day',
      'per day',
      'daily breakdown',
      'daily report',
      'حسب اليوم',
      'لكل يوم',
      'يوميا',
    ])) {
      return AiGroupBy.day;
    }
    return AiGroupBy.none;
  }

  bool _mentionsAllSpaces(String normalized) {
    return _matchesAnyPhrase(normalized, const <String>[
      'all spaces',
      'both spaces',
      'personal and business',
      'combined',
      'كل المساحات',
      'الشخصي والعمل',
      'الاثنين',
      'معا',
    ]);
  }

  Space? _resolveExplicitSpace(String normalized, List<Space> spaces) {
    for (final space in spaces) {
      final en = BilingualParser.normalize(space.nameEn);
      final ar = BilingualParser.normalize(space.nameAr);
      if ((en.isNotEmpty && _matchesAnyPhrase(normalized, <String>[en])) ||
          (ar.isNotEmpty && _matchesAnyPhrase(normalized, <String>[ar]))) {
        return space;
      }
    }

    if (_matchesAnyPhrase(normalized, const <String>[
      'business',
      'work',
      'job',
      'shop',
      'store',
      'company',
      'office',
      'client',
      'عمل',
      'العمل',
      'شغل',
      'الشغل',
      'بيزنس',
      'متجر',
      'محل',
      'شركه',
      'تجاره',
    ])) {
      return spaces.where((s) => s.kind == SpaceKind.business).firstOrNull;
    }

    if (_matchesAnyPhrase(normalized, const <String>[
      'personal',
      'home',
      'house',
      'private',
      'family life',
      'شخصي',
      'شخصيه',
      'للبيت',
      'البيت',
      'المنزل',
      'خاص',
    ])) {
      return spaces.where((s) => s.kind == SpaceKind.personal).firstOrNull;
    }

    return null;
  }

  Account? _resolveAccount(String normalized, List<Account> accounts) {
    for (final account in accounts) {
      final en = BilingualParser.normalize(account.nameEn);
      final ar = BilingualParser.normalize(account.nameAr);
      if ((en.isNotEmpty && _matchesAnyPhrase(normalized, <String>[en])) ||
          (ar.isNotEmpty && _matchesAnyPhrase(normalized, <String>[ar]))) {
        return account;
      }
    }

    const typeKeywords = <AccountType, List<String>>{
      AccountType.cash: <String>[
        'cash',
        'كاش',
        'نقدي',
        'نقدا',
        'نقد',
        'فكه',
        'جيب',
      ],
      AccountType.bank: <String>[
        'bank',
        'checking',
        'savings',
        'بنك',
        'البنك',
        'بنكي',
        'حساب بنكي',
        'انستاباي',
        'instapay',
      ],
      AccountType.card: <String>[
        'card',
        'visa',
        'mastercard',
        'credit',
        'debit',
        'كارت',
        'بطاقه',
        'فيزا',
      ],
      AccountType.wallet: <String>[
        'wallet',
        'vodafone cash',
        'محفظه',
        'فودافون كاش',
        'اورانج كاش',
      ],
    };

    for (final entry in typeKeywords.entries) {
      if (_matchesAnyPhrase(normalized, entry.value)) {
        final match = accounts.where((a) => a.type == entry.key).firstOrNull;
        if (match != null) {
          return match;
        }
      }
    }
    return null;
  }

  ({String? fromId, String? toId}) _resolveTransferAccounts(
    String normalized,
    List<Account> accounts,
  ) {
    final enSplit = RegExp(r'\bfrom\b(.+?)\bto\b(.+)').firstMatch(normalized);
    final arSplit = RegExp(r'(?:^|\s)من\s+(.+?)\s+(?:الي|إلى|ل|لـ)\s*(.+)')
        .firstMatch(normalized);
    final match = enSplit ?? arSplit;
    if (match != null) {
      final fromPart = match.group(1) ?? '';
      final toPart = match.group(2) ?? '';
      final fromAccount = _resolveAccount(fromPart, accounts);
      final toAccount = _resolveAccount(toPart, accounts);
      if (fromAccount != null &&
          toAccount != null &&
          fromAccount.id != toAccount.id) {
        return (fromId: fromAccount.id, toId: toAccount.id);
      }
    }

    final ordered = <Account>[];
    for (final account in accounts) {
      final en = BilingualParser.normalize(account.nameEn);
      final ar = BilingualParser.normalize(account.nameAr);
      if ((en.isNotEmpty && normalized.contains(en)) ||
          (ar.isNotEmpty && normalized.contains(ar))) {
        ordered.add(account);
      }
    }
    if (ordered.length >= 2) {
      return (fromId: ordered[0].id, toId: ordered[1].id);
    }

    final first =
        _resolveAccount(normalized, accounts) ??
        (accounts.isNotEmpty ? accounts.first : null);
    final second = accounts.where((a) => a.id != first?.id).firstOrNull;
    return (fromId: first?.id, toId: second?.id);
  }

  /// Returns the category whose name or curated synonym appears in [input].
  ///
  /// Exposed so the local-LLM schema can ground category IDs in the same
  /// bilingual vocabulary as the deterministic parser.
  static Category? matchCategory(
    String input,
    List<Category> categories, {
    TxnType? typeHint,
    SpaceKind? spaceHint,
  }) {
    if (input.trim().isEmpty) {
      return null;
    }
    return _resolveCategory(
      BilingualParser.normalize(input),
      categories,
      typeHint: typeHint,
      spaceHint: spaceHint,
    );
  }

  static Category? _resolveCategory(
    String normalized,
    List<Category> categories, {
    TxnType? typeHint,
    SpaceKind? spaceHint,
  }) {
    final candidates = categories.where((c) {
      if (typeHint == TxnType.income && c.kind != CategoryKind.income) {
        return false;
      }
      if (typeHint == TxnType.expense && c.kind != CategoryKind.expense) {
        return false;
      }
      return true;
    }).toList();

    Category? best;
    var bestScore = 0;

    for (final category in candidates) {
      var score = 0;
      final en = BilingualParser.normalize(category.nameEn);
      final ar = BilingualParser.normalize(category.nameAr);

      if (en.isNotEmpty && _matchesAnyPhrase(normalized, <String>[en])) {
        score += 100;
      }
      if (ar.isNotEmpty && _matchesAnyPhrase(normalized, <String>[ar])) {
        score += 100;
      }

      final synonyms = _categorySynonyms[category.id];
      if (synonyms != null) {
        for (final syn in synonyms) {
          if (_matchesAnyPhrase(normalized, <String>[syn])) {
            score += 75;
            break;
          }
        }
      }

      if (score > 0 && spaceHint != null && category.appliesTo(spaceHint)) {
        score += 20;
      }

      if (score > bestScore) {
        bestScore = score;
        best = category;
      }
    }

    return best;
  }

  String _extractCleanNote(
    String rawInput, {
    String? amountMatched,
    String? dateMatched,
    Category? matchedCategory,
    required List<Account> accounts,
    required List<Space> spaces,
  }) {
    var note = rawInput.trim();
    if (amountMatched != null && amountMatched.isNotEmpty) {
      note = note.replaceFirst(
        RegExp(RegExp.escape(amountMatched), caseSensitive: false),
        ' ',
      );
    }
    if (dateMatched != null && dateMatched.isNotEmpty) {
      note = note.replaceFirst(
        RegExp(RegExp.escape(dateMatched), caseSensitive: false),
        ' ',
      );
    }

    // Remove noise words and matched account/space labels, keeping descriptive nouns.
    final stripTokens = <String>{
      ..._stopWords,
      for (final s in spaces) ...<String>[
        BilingualParser.normalize(s.nameEn),
        BilingualParser.normalize(s.nameAr),
      ],
      for (final a in accounts) ...<String>[
        BilingualParser.normalize(a.nameEn),
        BilingualParser.normalize(a.nameAr),
      ],
    };

    final rawWords = note.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final kept = <String>[];
    for (final word in rawWords) {
      final norm = BilingualParser.normalize(
        word.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), ''),
      );
      if (norm.isEmpty || stripTokens.contains(norm)) {
        continue;
      }
      if (matchedCategory != null) {
        final catEn = BilingualParser.normalize(matchedCategory.nameEn);
        final catAr = BilingualParser.normalize(matchedCategory.nameAr);
        if ((norm == catEn || norm == catAr) && rawWords.length > 2) {
          // Keep category word if there is nothing else descriptive; otherwise skip duplicate.
          continue;
        }
      }
      kept.add(word);
    }

    return kept.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _extractFilterKeyword(
    String rawInput, {
    String? amountMatched,
    String? dateMatched,
    Category? matchedCategory,
    required List<Account> accounts,
    required List<Space> spaces,
  }) {
    final cleaned = _extractCleanNote(
      rawInput,
      amountMatched: amountMatched,
      dateMatched: dateMatched,
      matchedCategory: matchedCategory,
      accounts: accounts,
      spaces: spaces,
    );
    final norm = BilingualParser.normalize(cleaned);
    if (norm.length < 2) {
      return '';
    }
    return cleaned;
  }

  static bool _matchesAnyPhrase(String normalized, List<String> phrases) {
    for (final phrase in phrases) {
      final p = phrase.trim();
      if (p.isEmpty) {
        continue;
      }
      final regex = RegExp(
        r'(?:^|\s)' + RegExp.escape(p) + r'(?:\s|[؟?.,!]|$)',
      );
      if (regex.hasMatch(normalized)) {
        return true;
      }
    }
    return false;
  }

  static const Set<String> _stopWords = <String>{
    // English command & connector words
    'add',
    'log',
    'record',
    'create',
    'delete',
    'remove',
    'erase',
    'undo',
    'show',
    'me',
    'list',
    'find',
    'search',
    'total',
    'sum',
    'how',
    'much',
    'many',
    'did',
    'i',
    'spent',
    'spend',
    'spending',
    'paid',
    'pay',
    'bought',
    'buy',
    'received',
    'earned',
    'transfer',
    'transferred',
    'moved',
    'expense',
    'expenses',
    'income',
    'transaction',
    'transactions',
    'last',
    'latest',
    'recent',
    'the',
    'a',
    'an',
    'for',
    'on',
    'to',
    'from',
    'in',
    'at',
    'of',
    'with',
    'by',
    'my',
    'and',
    'personal',
    'business',
    'work',
    'cash',
    'bank',
    'card',
    'wallet',
    'egp',
    'usd',
    'sar',
    'aed',
    'eur',
    'gbp',
    'pounds',
    'pound',
    'dollars',
    'dollar',
    'riyal',
    'riyals',
    'bucks',
    'today',
    'yesterday',
    'this',
    'month',
    'week',
    'year',
    // Arabic command & connector words
    'اضف',
    'ضيف',
    'سجل',
    'احذف',
    'حذف',
    'امسح',
    'مسح',
    'الغي',
    'شيل',
    'وريني',
    'اعرض',
    'عرض',
    'كم',
    'كام',
    'اجمالي',
    'مجموع',
    'صرفت',
    'دفعت',
    'اشتريت',
    'استلمت',
    'قبضت',
    'جالي',
    'كسبت',
    'حولت',
    'تحويل',
    'مصروف',
    'مصروفات',
    'مصاريف',
    'دخل',
    'معامله',
    'معاملات',
    'اخر',
    'الاخيره',
    'من',
    'الي',
    'على',
    'علي',
    'في',
    'عن',
    'ل',
    'ب',
    'مع',
    'شخصي',
    'شخصيه',
    'شغل',
    'الشغل',
    'عمل',
    'العمل',
    'بيزنس',
    'كاش',
    'نقدي',
    'نقدا',
    'بنك',
    'البنك',
    'محفظه',
    'جنيه',
    'جنيهات',
    'ريال',
    'درهم',
    'دينار',
    'دولار',
    'اليوم',
    'النهارده',
    'امس',
    'امبارح',
    'الشهر',
    'الاسبوع',
    'ده',
    'دي',
    'الماضي',
    'اللي',
    'فات',
  };

  static const Map<String, List<String>> _categorySynonyms =
      <String, List<String>>{
        'cat_groceries': <String>[
          'groceries',
          'grocery',
          'supermarket',
          'market',
          'vegetables',
          'fruit',
          'milk',
          'bread',
          'سوبرماركت',
          'سوبر ماركت',
          'بقاله',
          'خضار',
          'فاكهه',
          'اكل البيت',
          'مقاضي',
          'تموين',
        ],
        'cat_dining': <String>[
          'dining',
          'restaurant',
          'food',
          'lunch',
          'dinner',
          'breakfast',
          'coffee',
          'cafe',
          'tea',
          'snack',
          'pizza',
          'burger',
          'مطعم',
          'مطاعم',
          'غداء',
          'غدا',
          'عشاء',
          'فطار',
          'فطور',
          'قهوه',
          'كافيه',
          'شاي',
          'اكل',
          'وجبه',
        ],
        'cat_transport': <String>[
          'transport',
          'transportation',
          'uber',
          'careem',
          'taxi',
          'fuel',
          'gas',
          'petrol',
          'metro',
          'bus',
          'parking',
          'مواصلات',
          'اوبر',
          'كريم',
          'تاكسي',
          'بنزين',
          'وقود',
          'مترو',
          'اتوبيس',
          'باركنج',
          'ركنه',
        ],
        'cat_housing': <String>[
          'housing',
          'rent',
          'apartment',
          'home rent',
          'سكن',
          'ايجار',
          'ايجار البيت',
          'شقه',
        ],
        'cat_utilities': <String>[
          'utilities',
          'electricity',
          'water',
          'internet',
          'wifi',
          'phone bill',
          'mobile',
          'bill',
          'bills',
          'فواتير',
          'فاتوره',
          'كهرباء',
          'مياه',
          'ميه',
          'نت',
          'انترنت',
          'شحن موبايل',
          'باقه',
          'غاز',
        ],
        'cat_health': <String>[
          'health',
          'medical',
          'doctor',
          'hospital',
          'clinic',
          'pharmacy',
          'medicine',
          'صحه',
          'دكتور',
          'طبيب',
          'مستشفي',
          'عياده',
          'صيدليه',
          'دواء',
          'ادويه',
          'علاج',
          'تحاليل',
        ],
        'cat_education': <String>[
          'education',
          'course',
          'courses',
          'books',
          'tuition',
          'school',
          'university',
          'تعليم',
          'كورس',
          'كورسات',
          'كتب',
          'مصاريف مدرسه',
          'جامعه',
          'دروس',
        ],
        'cat_shopping': <String>[
          'shopping',
          'clothes',
          'shoes',
          'amazon',
          'mall',
          'gift',
          'تسوق',
          'لبس',
          'ملابس',
          'احذيه',
          'مول',
          'شوبينج',
        ],
        'cat_subscriptions': <String>[
          'subscription',
          'subscriptions',
          'netflix',
          'spotify',
          'icloud',
          'software',
          'اشتراك',
          'اشتراكات',
          'نتفليكس',
          'باقه شهريه',
        ],
        'cat_family': <String>[
          'family',
          'kids',
          'children',
          'parents',
          'عائله',
          'اسره',
          'اطفال',
          'اولاد',
          'مصروف البيت',
        ],
        'cat_charity': <String>[
          'charity',
          'donation',
          'zakat',
          'sadaqah',
          'صدقه',
          'زكاه',
          'تبرع',
          'خير',
        ],
        'cat_supplies': <String>[
          'supplies',
          'office supplies',
          'packaging',
          'paper',
          'مستلزمات',
          'ادوات مكتبيه',
          'تغليف',
          'خامات',
        ],
        'cat_inventory': <String>[
          'inventory',
          'stock',
          'goods',
          'merchandise',
          'wholesale',
          'مخزون',
          'بضاعه',
          'جمله',
        ],
        'cat_business_rent': <String>[
          'business rent',
          'office rent',
          'shop rent',
          'store rent',
          'ايجار العمل',
          'ايجار المحل',
          'ايجار المكتب',
          'ايجار الشركه',
        ],
        'cat_business_utilities': <String>[
          'business utilities',
          'office internet',
          'shop electricity',
          'مرافق العمل',
          'كهرباء المحل',
          'نت المكتب',
        ],
        'cat_salaries': <String>[
          'salaries',
          'payroll',
          'staff',
          'wages',
          'employee',
          'رواتب',
          'مرتبات',
          'اجور',
          'موظفين',
          'عمال',
        ],
        'cat_marketing': <String>[
          'marketing',
          'ads',
          'advertising',
          'facebook ads',
          'promo',
          'تسويق',
          'اعلانات',
          'دعايه',
          'اعلان',
        ],
        'cat_shipping': <String>[
          'shipping',
          'delivery',
          'courier',
          'freight',
          'نقل وشحن',
          'شحن',
          'توصيل',
          'دليفري',
          'مندوب',
        ],
        'cat_equipment': <String>[
          'equipment',
          'laptop',
          'tools',
          'machine',
          'hardware',
          'معدات',
          'اجهزه',
          'لابتوب',
          'ماكينه',
        ],
        'cat_maintenance': <String>[
          'maintenance',
          'repair',
          'fix',
          'service',
          'صيانه',
          'تصليح',
          'اصلاح',
        ],
        'cat_taxes': <String>['tax', 'taxes', 'vat', 'ضرائب', 'ضريبه', 'ضرايب'],
        'cat_fees': <String>[
          'fees',
          'commission',
          'bank fee',
          'رسوم',
          'عموله',
          'مصروفات بنكيه',
        ],
        'cat_salary': <String>[
          'salary',
          'paycheck',
          'wage',
          'bonus',
          'راتب',
          'مرتب',
          'معاش',
          'مكافاه',
          'حافز',
        ],
        'cat_freelance': <String>[
          'freelance',
          'consulting',
          'gig',
          'side project',
          'عمل حر',
          'فريلانس',
          'استشاره',
        ],
        'cat_gifts': <String>['gift', 'gifts', 'هدايا', 'هديه', 'عيديه'],
        'cat_investment': <String>[
          'investment',
          'dividend',
          'interest',
          'stocks',
          'profit',
          'استثمار',
          'عائد',
          'اسهم',
          'ارباح',
        ],
        'cat_sales': <String>[
          'sales',
          'sale',
          'sold',
          'orders',
          'مبيعات',
          'بيع',
          'بيعه',
          'اوردرات',
        ],
        'cat_services': <String>[
          'services',
          'service',
          'client payment',
          'invoice',
          'خدمات',
          'خدمه',
          'فاتوره عميل',
          'دفعه عميل',
        ],
        'cat_online_sales': <String>[
          'online sales',
          'ecommerce',
          'website',
          'shopify',
          'مبيعات اونلاين',
          'اونلاين',
          'متجر الكتروني',
        ],
      };
}
