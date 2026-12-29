import '../models/account.dart';
import '../models/category.dart';
import '../models/enums.dart';
import '../models/space.dart';
import '../models/txn.dart';
import '../services/finance_service.dart';

enum AiIntentKind {
  addTransaction,
  removeTransaction,
  aggregate,
  generateReport,
  help,
  unknown,
}

enum AiEngineMode {
  builtInNlu('built_in_nlu'),
  hybridLocalLlm('hybrid_local_llm');

  const AiEngineMode(this.code);

  final String code;

  static AiEngineMode fromCode(String? code) {
    return values.firstWhere(
      (value) => value.code == code,
      orElse: () => AiEngineMode.builtInNlu,
    );
  }
}

enum AiAggregateMetric {
  sum,
  count,
  average,
  max,
  min,
  net,
  balance,
  compare,
  list,
}

enum AiGroupBy { none, category, space, account, month, week, quarter, year, day }

enum AiPeriodSource { userInput, deterministic, llm, defaultFallback }

class AiDateRange {
  const AiDateRange({
    this.startDateKey,
    this.endDateKey,
    required this.labelEn,
    required this.labelAr,
    this.monthKey,
    this.periodCode,
    this.source = AiPeriodSource.deterministic,
  });

  final String? startDateKey;
  final String? endDateKey;
  final String labelEn;
  final String labelAr;
  final String? monthKey;

  /// Canonical period identifier such as [last_week] or [this_month], when
  /// the range came from a recognized relative period.
  final String? periodCode;

  /// Where this range came from. A [defaultFallback] range was not explicitly
  /// requested by the user.
  final AiPeriodSource source;

  AiDateRange copyWith({
    String? startDateKey,
    String? endDateKey,
    String? labelEn,
    String? labelAr,
    String? monthKey,
    String? periodCode,
    AiPeriodSource? source,
  }) {
    return AiDateRange(
      startDateKey: startDateKey ?? this.startDateKey,
      endDateKey: endDateKey ?? this.endDateKey,
      labelEn: labelEn ?? this.labelEn,
      labelAr: labelAr ?? this.labelAr,
      monthKey: monthKey ?? this.monthKey,
      periodCode: periodCode ?? this.periodCode,
      source: source ?? this.source,
    );
  }

  String localizedLabel(String locale) => locale == 'ar' ? labelAr : labelEn;

  bool matchesDateKey(String key) {
    if (startDateKey != null && key.compareTo(startDateKey!) < 0) {
      return false;
    }
    if (endDateKey != null && key.compareTo(endDateKey!) > 0) {
      return false;
    }
    return true;
  }
}

class AiContext {
  const AiContext({
    required this.spaces,
    required this.accounts,
    required this.categories,
    required this.activeSpaceId,
    required this.currencyCode,
    required this.locale,
    required this.now,
  });

  final List<Space> spaces;
  final List<Account> accounts;
  final List<Category> categories;
  final String activeSpaceId;
  final String currencyCode;
  final String locale;
  final DateTime now;
}

class AiTransactionDraft {
  const AiTransactionDraft({
    required this.type,
    required this.dateKey,
    this.amountMinor,
    this.spaceId,
    this.accountId,
    this.toAccountId,
    this.categoryId,
    this.note = '',
    this.confidence = 1.0,
  });

  final TxnType type;
  final int? amountMinor;
  final String? spaceId;
  final String? accountId;
  final String? toAccountId;
  final String? categoryId;
  final String dateKey;
  final String note;
  final double confidence;

  bool get isComplete {
    if (amountMinor == null || amountMinor! <= 0) {
      return false;
    }
    if (spaceId == null || spaceId!.isEmpty) {
      return false;
    }
    if (accountId == null || accountId!.isEmpty) {
      return false;
    }
    if (type == TxnType.transfer &&
        (toAccountId == null ||
            toAccountId!.isEmpty ||
            toAccountId == accountId)) {
      return false;
    }
    return true;
  }

  AiTransactionDraft copyWith({
    TxnType? type,
    int? amountMinor,
    bool clearAmount = false,
    String? spaceId,
    String? accountId,
    String? toAccountId,
    bool clearToAccount = false,
    String? categoryId,
    bool clearCategory = false,
    String? dateKey,
    String? note,
    double? confidence,
  }) {
    return AiTransactionDraft(
      type: type ?? this.type,
      amountMinor: clearAmount ? null : (amountMinor ?? this.amountMinor),
      spaceId: spaceId ?? this.spaceId,
      accountId: accountId ?? this.accountId,
      toAccountId: clearToAccount ? null : (toAccountId ?? this.toAccountId),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      dateKey: dateKey ?? this.dateKey,
      note: note ?? this.note,
      confidence: confidence ?? this.confidence,
    );
  }
}

class AiTransactionFilter {
  const AiTransactionFilter({
    this.type,
    this.spaceId,
    this.categoryId,
    this.accountId,
    this.dateRange,
    this.minAmountMinor,
    this.maxAmountMinor,
    this.exactAmountMinor,
    this.noteQuery,
    this.limit,
    this.latestOnly = false,
  });

  final TxnType? type;
  final String? spaceId;
  final String? categoryId;
  final String? accountId;
  final AiDateRange? dateRange;
  final int? minAmountMinor;
  final int? maxAmountMinor;
  final int? exactAmountMinor;
  final String? noteQuery;
  final int? limit;
  final bool latestOnly;
}

sealed class AiParsedCommand {
  const AiParsedCommand({
    required this.kind,
    required this.rawInput,
    required this.engineSource,
  });

  final AiIntentKind kind;
  final String rawInput;
  final String engineSource;
}

class AiAddCommand extends AiParsedCommand {
  const AiAddCommand({
    required this.draft,
    required super.rawInput,
    required super.engineSource,
  }) : super(kind: AiIntentKind.addTransaction);

  final AiTransactionDraft draft;
}

class AiRemoveCommand extends AiParsedCommand {
  const AiRemoveCommand({
    required this.filter,
    required super.rawInput,
    required super.engineSource,
  }) : super(kind: AiIntentKind.removeTransaction);

  final AiTransactionFilter filter;
}

class AiAggregateCommand extends AiParsedCommand {
  const AiAggregateCommand({
    required this.metric,
    required this.filter,
    this.groupBy = AiGroupBy.none,
    this.comparePreviousPeriod = false,
    this.compareSpaces = false,
    this.comparisonDateRange,
    required super.rawInput,
    required super.engineSource,
  }) : super(kind: AiIntentKind.aggregate);

  final AiAggregateMetric metric;
  final AiTransactionFilter filter;
  final AiGroupBy groupBy;
  final bool comparePreviousPeriod;
  final bool compareSpaces;

  /// Explicit second period for comparisons such as "compare January vs March".
  /// When null, the previous equal-length period is computed automatically.
  final AiDateRange? comparisonDateRange;
}

class AiReportCommand extends AiParsedCommand {
  const AiReportCommand({
    this.spaceId,
    this.dateRange,
    this.comparisonDateRange,
    this.accountId,
    this.categoryId,
    this.type,
    this.noteQuery,
    this.minAmountMinor,
    this.maxAmountMinor,
    this.groupBy = AiGroupBy.none,
    this.includeComparison = true,
    this.includeBudgets = true,
    required super.rawInput,
    required super.engineSource,
  }) : super(kind: AiIntentKind.generateReport);

  final String? spaceId;
  final AiDateRange? dateRange;
  final AiDateRange? comparisonDateRange;
  final String? accountId;
  final String? categoryId;
  final TxnType? type;
  final String? noteQuery;
  final int? minAmountMinor;
  final int? maxAmountMinor;
  final AiGroupBy groupBy;
  final bool includeComparison;
  final bool includeBudgets;
}

class AiHelpCommand extends AiParsedCommand {
  const AiHelpCommand({required super.rawInput, required super.engineSource})
    : super(kind: AiIntentKind.help);
}

class AiUnknownCommand extends AiParsedCommand {
  const AiUnknownCommand({
    required super.rawInput,
    required super.engineSource,
    required this.reasonEn,
    required this.reasonAr,
  }) : super(kind: AiIntentKind.unknown);

  final String reasonEn;
  final String reasonAr;
}

class AiBreakdownItem {
  const AiBreakdownItem({
    required this.id,
    required this.labelEn,
    required this.labelAr,
    required this.amountMinor,
    required this.count,
    this.colorValue,
    this.iconKey,
  });

  final String id;
  final String labelEn;
  final String labelAr;
  final int amountMinor;
  final int count;
  final int? colorValue;
  final String? iconKey;

  String localizedLabel(String locale) => locale == 'ar' ? labelAr : labelEn;
}

class AiSpaceSummary {
  const AiSpaceSummary({
    required this.space,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.count,
  });

  final Space space;
  final int incomeMinor;
  final int expenseMinor;
  final int count;

  int get netMinor => incomeMinor - expenseMinor;
}

class AiPeriodBreakdown {
  const AiPeriodBreakdown({
    required this.bucketKey,
    required this.labelEn,
    required this.labelAr,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.transferMinor,
    required this.count,
  });

  final String bucketKey;
  final String labelEn;
  final String labelAr;
  final int incomeMinor;
  final int expenseMinor;
  final int transferMinor;
  final int count;

  int get netMinor => incomeMinor - expenseMinor;

  String localizedLabel(String locale) => locale == 'ar' ? labelAr : labelEn;
}

class AiFinancialReport {
  const AiFinancialReport({
    required this.periodLabelEn,
    required this.periodLabelAr,
    this.periodStartDateKey,
    this.periodEndDateKey,
    required this.spaceId,
    required this.spaceLabelEn,
    required this.spaceLabelAr,
    required this.currencyCode,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.transferMinor,
    required this.transactionCount,
    required this.spaceSummaries,
    required this.topExpenseCategories,
    required this.topIncomeCategories,
    required this.accountBalances,
    required this.budgetProgress,
    required this.transactions,
    this.previousIncomeMinor,
    this.previousExpenseMinor,
    this.previousPeriodLabelEn,
    this.previousPeriodLabelAr,
    this.groupBy = AiGroupBy.none,
    this.periodBreakdown = const <AiPeriodBreakdown>[],
  });

  final String periodLabelEn;
  final String periodLabelAr;
  final String? periodStartDateKey;
  final String? periodEndDateKey;
  final String spaceId;
  final String spaceLabelEn;
  final String spaceLabelAr;
  final String currencyCode;
  final int incomeMinor;
  final int expenseMinor;
  final int transferMinor;
  final int transactionCount;
  final List<AiSpaceSummary> spaceSummaries;
  final List<CategoryTotal> topExpenseCategories;
  final List<CategoryTotal> topIncomeCategories;
  final List<AccountBalance> accountBalances;
  final List<BudgetProgress> budgetProgress;
  final List<Txn> transactions;
  final int? previousIncomeMinor;
  final int? previousExpenseMinor;
  final String? previousPeriodLabelEn;
  final String? previousPeriodLabelAr;
  final AiGroupBy groupBy;
  final List<AiPeriodBreakdown> periodBreakdown;

  String? localizedPreviousPeriod(String locale) =>
      locale == 'ar' ? previousPeriodLabelAr : previousPeriodLabelEn;

  int get netMinor => incomeMinor - expenseMinor;

  double? get savingsRate {
    if (incomeMinor <= 0) {
      return null;
    }
    return ((incomeMinor - expenseMinor) / incomeMinor) * 100;
  }

  String localizedPeriod(String locale) =>
      locale == 'ar' ? periodLabelAr : periodLabelEn;

  String localizedSpace(String locale) =>
      locale == 'ar' ? spaceLabelAr : spaceLabelEn;
}

sealed class AiPayload {
  const AiPayload();
}

class AiPendingAddPayload extends AiPayload {
  const AiPendingAddPayload({required this.draft});

  final AiTransactionDraft draft;
}

class AiPendingRemovePayload extends AiPayload {
  const AiPendingRemovePayload({required this.matches, required this.filter});

  final List<Txn> matches;
  final AiTransactionFilter filter;
}

class AiAggregatePayload extends AiPayload {
  const AiAggregatePayload({
    required this.metric,
    required this.currencyCode,
    required this.periodLabelEn,
    required this.periodLabelAr,
    this.periodStartDateKey,
    this.periodEndDateKey,
    required this.spaceLabelEn,
    required this.spaceLabelAr,
    required this.totalMinor,
    required this.count,
    required this.averageMinor,
    required this.maxMinor,
    required this.minMinor,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.breakdown,
    required this.matchedTransactions,
    required this.accountBalances,
    this.spaceSummaries = const <AiSpaceSummary>[],
    this.previousPeriodMinor,
    this.previousPeriodLabelEn,
    this.previousPeriodLabelAr,
    this.previousPeriodCount,
  });

  final AiAggregateMetric metric;
  final String currencyCode;
  final String periodLabelEn;
  final String periodLabelAr;
  final String? periodStartDateKey;
  final String? periodEndDateKey;
  final String spaceLabelEn;
  final String spaceLabelAr;
  final int totalMinor;
  final int count;
  final int averageMinor;
  final int maxMinor;
  final int minMinor;
  final int incomeMinor;
  final int expenseMinor;
  final List<AiBreakdownItem> breakdown;
  final List<Txn> matchedTransactions;
  final List<AccountBalance> accountBalances;
  final List<AiSpaceSummary> spaceSummaries;
  final int? previousPeriodMinor;
  final String? previousPeriodLabelEn;
  final String? previousPeriodLabelAr;
  final int? previousPeriodCount;

  int get netMinor => incomeMinor - expenseMinor;

  String localizedPeriod(String locale) =>
      locale == 'ar' ? periodLabelAr : periodLabelEn;

  String localizedSpace(String locale) =>
      locale == 'ar' ? spaceLabelAr : spaceLabelEn;
}

class AiReportPayload extends AiPayload {
  const AiReportPayload({required this.report});

  final AiFinancialReport report;
}

class AiHelpPayload extends AiPayload {
  const AiHelpPayload({required this.examplesEn, required this.examplesAr});

  final List<String> examplesEn;
  final List<String> examplesAr;
}

class AiExecutionResult {
  const AiExecutionResult({
    required this.command,
    required this.messageEn,
    required this.messageAr,
    this.payload,
  });

  final AiParsedCommand command;
  final String messageEn;
  final String messageAr;
  final AiPayload? payload;

  String localizedMessage(String locale) =>
      locale == 'ar' ? messageAr : messageEn;
}
