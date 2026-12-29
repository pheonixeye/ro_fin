import 'dart:math' as math;

import '../models/account.dart';
import '../models/budget.dart';
import '../models/category.dart';
import '../models/enums.dart';
import '../models/space.dart';
import '../models/txn.dart';
import '../services/finance_service.dart';
import '../utils/date_utils.dart';
import '../utils/money.dart';
import 'ai_models.dart';
import 'bilingual_parser.dart';

/// Deterministically executes validated [AiParsedCommand] objects against
/// Rofin's local financial records (transactions, accounts, categories, spaces,
/// and budgets) without any external calls or arithmetic hallucination.
abstract final class FinancialQueryExecutor {
  static AiExecutionResult execute({
    required AiParsedCommand command,
    required List<Txn> transactions,
    required List<Account> accounts,
    required List<Category> categories,
    required List<Space> spaces,
    required List<Budget> budgets,
    required String currencyCode,
    required DateTime now,
  }) {
    switch (command) {
      case AiAddCommand():
        return _executeAddPreview(
          command: command,
          accounts: accounts,
          categories: categories,
          spaces: spaces,
          currencyCode: currencyCode,
        );
      case AiRemoveCommand():
        return _executeRemovePreview(
          command: command,
          transactions: transactions,
          accounts: accounts,
          categories: categories,
          spaces: spaces,
        );
      case AiAggregateCommand():
        return _executeAggregate(
          command: command,
          transactions: transactions,
          accounts: accounts,
          categories: categories,
          spaces: spaces,
          currencyCode: currencyCode,
          now: now,
        );
      case AiReportCommand():
        return _executeReport(
          command: command,
          transactions: transactions,
          accounts: accounts,
          categories: categories,
          spaces: spaces,
          budgets: budgets,
          currencyCode: currencyCode,
          now: now,
        );
      case AiHelpCommand():
        return _executeHelp(command);
      case AiUnknownCommand():
        return AiExecutionResult(
          command: command,
          messageEn: command.reasonEn,
          messageAr: command.reasonAr,
        );
    }
  }

  static AiExecutionResult _executeAddPreview({
    required AiAddCommand command,
    required List<Account> accounts,
    required List<Category> categories,
    required List<Space> spaces,
    required String currencyCode,
  }) {
    final draft = command.draft;
    final space = spaces.where((s) => s.id == draft.spaceId).firstOrNull;
    final account = accounts.where((a) => a.id == draft.accountId).firstOrNull;
    final toAccount = accounts
        .where((a) => a.id == draft.toAccountId)
        .firstOrNull;
    final category = categories
        .where((c) => c.id == draft.categoryId)
        .firstOrNull;

    final amountStr = draft.amountMinor != null
        ? formatMoney(draft.amountMinor!, currencyCode, locale: 'en_US')
        : '—';
    final amountStrAr = draft.amountMinor != null
        ? formatMoney(draft.amountMinor!, currencyCode, locale: 'ar_EG')
        : '—';

    final typeEn = switch (draft.type) {
      TxnType.income => 'income',
      TxnType.expense => 'expense',
      TxnType.transfer => 'transfer',
    };
    final typeAr = switch (draft.type) {
      TxnType.income => 'دخل',
      TxnType.expense => 'مصروف',
      TxnType.transfer => 'تحويل',
    };

    final detailsEn = <String>[
      if (category != null) category.nameEn,
      if (space != null) space.nameEn,
      if (draft.type == TxnType.transfer && toAccount != null)
        '${account?.nameEn ?? ''} → ${toAccount.nameEn}'
      else if (account != null)
        account.nameEn,
    ].join(' · ');

    final detailsAr = <String>[
      if (category != null) category.nameAr,
      if (space != null) space.nameAr,
      if (draft.type == TxnType.transfer && toAccount != null)
        '${account?.nameAr ?? ''} ← ${toAccount.nameAr}'
      else if (account != null)
        account.nameAr,
    ].join(' · ');

    return AiExecutionResult(
      command: command,
      messageEn: draft.amountMinor == null
          ? 'Please enter an amount to save this $typeEn.'
          : 'Ready to save $typeEn of $amountStr ($detailsEn). Confirm below.',
      messageAr: draft.amountMinor == null
          ? 'من فضلك أدخل المبلغ لحفظ هذا الـ$typeAr.'
          : 'جاهز لحفظ $typeAr بقيمة $amountStrAr ($detailsAr). أكّد أدناه.',
      payload: AiPendingAddPayload(draft: draft),
    );
  }

  static AiExecutionResult _executeRemovePreview({
    required AiRemoveCommand command,
    required List<Txn> transactions,
    required List<Account> accounts,
    required List<Category> categories,
    required List<Space> spaces,
  }) {
    final sorted = _sortNewestFirst(transactions);
    final matches = filterTransactions(
      transactions: sorted,
      filter: command.filter,
      accounts: accounts,
      categories: categories,
    );

    final effectiveMatches = command.filter.latestOnly && matches.isNotEmpty
        ? <Txn>[matches.first]
        : matches.take(15).toList(growable: false);

    if (effectiveMatches.isEmpty) {
      return AiExecutionResult(
        command: command,
        messageEn: 'No matching transactions were found to delete.',
        messageAr: 'لم يتم العثور على معاملات مطابقة للحذف.',
        payload: AiPendingRemovePayload(
          matches: const <Txn>[],
          filter: command.filter,
        ),
      );
    }

    final count = effectiveMatches.length;
    return AiExecutionResult(
      command: command,
      messageEn: count == 1
          ? 'Found 1 matching transaction. Review and confirm deletion.'
          : 'Found $count matching transactions. Select which ones to delete.',
      messageAr: count == 1
          ? 'تم العثور على معاملة واحدة مطابقة. راجعها وأكّد الحذف.'
          : 'تم العثور على $count معاملات مطابقة. اختر ما تريد حذفه.',
      payload: AiPendingRemovePayload(
        matches: effectiveMatches,
        filter: command.filter,
      ),
    );
  }

  static AiExecutionResult _executeAggregate({
    required AiAggregateCommand command,
    required List<Txn> transactions,
    required List<Account> accounts,
    required List<Category> categories,
    required List<Space> spaces,
    required String currencyCode,
    required DateTime now,
  }) {
    final filter = command.filter;
    final range = filter.dateRange ?? BilingualParser.defaultMonthRange(now);
    final spaceId = filter.spaceId ?? 'all';
    final spaceLabel = _spaceLabels(spaceId, spaces);

    if (command.metric == AiAggregateMetric.balance) {
      final balances = FinanceService.accountBalances(accounts, transactions);
      final filteredBalances = filter.accountId == null
          ? balances
          : balances
                .where((b) => b.account.id == filter.accountId)
                .toList(growable: false);
      final total = filteredBalances.fold<int>(
        0,
        (sum, b) => sum + b.balanceMinor,
      );
      final totalEn = formatMoney(total, currencyCode, locale: 'en_US');
      final totalAr = formatMoney(total, currencyCode, locale: 'ar_EG');

      final breakdown = filteredBalances
          .map(
            (b) => AiBreakdownItem(
              id: b.account.id,
              labelEn: b.account.nameEn,
              labelAr: b.account.nameAr,
              amountMinor: b.balanceMinor,
              count: 1,
              colorValue: b.account.color,
              iconKey: b.account.iconKey,
            ),
          )
          .toList(growable: false);

      return AiExecutionResult(
        command: command,
        messageEn:
            'Total balance across ${filteredBalances.length} account(s): $totalEn.',
        messageAr:
            'إجمالي الرصيد في ${filteredBalances.length} حساب: $totalAr.',
        payload: AiAggregatePayload(
          metric: AiAggregateMetric.balance,
          currencyCode: currencyCode,
          periodLabelEn: 'Current balances',
          periodLabelAr: 'الأرصدة الحالية',
          spaceLabelEn: spaceLabel.en,
          spaceLabelAr: spaceLabel.ar,
          totalMinor: total,
          count: filteredBalances.length,
          averageMinor: 0,
          maxMinor: 0,
          minMinor: 0,
          incomeMinor: 0,
          expenseMinor: 0,
          breakdown: breakdown,
          matchedTransactions: const <Txn>[],
          accountBalances: filteredBalances,
        ),
      );
    }

    final sorted = _sortNewestFirst(transactions);
    final matched = filterTransactions(
      transactions: sorted,
      filter: filter,
      accounts: accounts,
      categories: categories,
    );

    var incomeMinor = 0;
    var expenseMinor = 0;
    var totalTargetMinor = 0;
    var maxMinor = 0;
    var minMinor = 0;

    final metricTargets = <Txn>[];
    for (final txn in matched) {
      if (txn.type == TxnType.income) {
        incomeMinor += txn.amountMinor;
      } else if (txn.type == TxnType.expense) {
        expenseMinor += txn.amountMinor;
      }
      if (filter.type != null || txn.type != TxnType.transfer) {
        metricTargets.add(txn);
      }
    }

    if (metricTargets.isNotEmpty) {
      minMinor = metricTargets.first.amountMinor;
      for (final txn in metricTargets) {
        totalTargetMinor += txn.amountMinor;
        maxMinor = math.max(maxMinor, txn.amountMinor);
        minMinor = math.min(minMinor, txn.amountMinor);
      }
    }

    final avgMinor = metricTargets.isEmpty
        ? 0
        : (totalTargetMinor / metricTargets.length).round();

    final spaceSummaries = command.compareSpaces
        ? _computeSpaceSummaries(
            transactions: sorted,
            spaces: spaces,
            range: range,
          )
        : const <AiSpaceSummary>[];

    final effectiveGroupBy = command.groupBy != AiGroupBy.none
        ? command.groupBy
        : (command.compareSpaces
              ? AiGroupBy.space
              : (filter.categoryId == null
                    ? AiGroupBy.category
                    : AiGroupBy.month));

    final breakdown = _buildBreakdown(
      transactions: metricTargets,
      groupBy: effectiveGroupBy,
      accounts: accounts,
      categories: categories,
      spaces: spaces,
    );

    int? previousPeriodMinor;
    String? previousPeriodLabelEn;
    String? previousPeriodLabelAr;
    int? previousPeriodCount;
    if (command.comparePreviousPeriod) {
      final prevRange =
          command.comparisonDateRange ?? _previousDateRange(range);
      if (prevRange != null) {
        final prevFilter = AiTransactionFilter(
          type: filter.type,
          spaceId: filter.spaceId,
          categoryId: filter.categoryId,
          accountId: filter.accountId,
          noteQuery: filter.noteQuery,
          dateRange: prevRange,
        );
        final prevMatches = filterTransactions(
          transactions: sorted,
          filter: prevFilter,
          accounts: accounts,
          categories: categories,
        );
        final prevTargets = filter.type != null
            ? prevMatches
            : prevMatches.where((t) => t.type != TxnType.transfer).toList();
        var prevIncome = 0;
        var prevExpense = 0;
        for (final txn in prevMatches) {
          if (txn.type == TxnType.income) prevIncome += txn.amountMinor;
          if (txn.type == TxnType.expense) prevExpense += txn.amountMinor;
        }
        final prevSum = prevTargets.fold<int>(0, (a, t) => a + t.amountMinor);
        final prevAvg = prevTargets.isEmpty
            ? 0
            : (prevSum / prevTargets.length).round();
        final prevMax = prevTargets.isEmpty
            ? 0
            : prevTargets.map((t) => t.amountMinor).reduce(math.max);
        final prevMin = prevTargets.isEmpty
            ? 0
            : prevTargets.map((t) => t.amountMinor).reduce(math.min);
        previousPeriodMinor = switch (command.metric) {
          AiAggregateMetric.count => prevTargets.length,
          AiAggregateMetric.average => prevAvg,
          AiAggregateMetric.max => prevMax,
          AiAggregateMetric.min => prevMin,
          AiAggregateMetric.net => prevIncome - prevExpense,
          AiAggregateMetric.compare =>
            filter.type == null ? prevIncome - prevExpense : prevSum,
          _ => prevSum,
        };
        previousPeriodCount = prevTargets.length;
        previousPeriodLabelEn = prevRange.labelEn;
        previousPeriodLabelAr = prevRange.labelAr;
      }
    }

    final netMinor = incomeMinor - expenseMinor;
    final displayMinor = switch (command.metric) {
      AiAggregateMetric.net => netMinor,
      AiAggregateMetric.average => avgMinor,
      AiAggregateMetric.max => maxMinor,
      AiAggregateMetric.min => minMinor,
      AiAggregateMetric.compare =>
        filter.type == null ? netMinor : totalTargetMinor,
      _ => totalTargetMinor,
    };

    final moneyEn = formatMoney(displayMinor, currencyCode, locale: 'en_US');
    final moneyAr = formatMoney(displayMinor, currencyCode, locale: 'ar_EG');
    final netEn = formatMoney(netMinor, currencyCode, locale: 'en_US');
    final netAr = formatMoney(netMinor, currencyCode, locale: 'ar_EG');

    var (msgEn, msgAr) = switch (command.metric) {
      AiAggregateMetric.count => (
        'Found ${metricTargets.length} matching transaction(s) in ${range.labelEn} (${spaceLabel.en}), totaling $moneyEn.',
        'تم العثور على ${metricTargets.length} معاملة مطابقة في ${range.labelAr} (${spaceLabel.ar})، بإجمالي $moneyAr.',
      ),
      AiAggregateMetric.average => (
        'Average across ${metricTargets.length} transaction(s) in ${range.labelEn}: $moneyEn.',
        'المتوسط عبر ${metricTargets.length} معاملة في ${range.labelAr}: $moneyAr.',
      ),
      AiAggregateMetric.max => (
        'Highest transaction in ${range.labelEn} (${spaceLabel.en}): $moneyEn.',
        'أعلى معاملة في ${range.labelAr} (${spaceLabel.ar}): $moneyAr.',
      ),
      AiAggregateMetric.min => (
        'Lowest transaction in ${range.labelEn} (${spaceLabel.en}): $moneyEn.',
        'أقل معاملة في ${range.labelAr} (${spaceLabel.ar}): $moneyAr.',
      ),
      AiAggregateMetric.net => (
        'Net result for ${range.labelEn} (${spaceLabel.en}): $netEn.',
        'الصافي في ${range.labelAr} (${spaceLabel.ar}): $netAr.',
      ),
      AiAggregateMetric.compare => switch (filter.type) {
        TxnType.expense => (
          'Comparison for ${range.labelEn}: expenses are $moneyEn across ${metricTargets.length} transaction(s).',
          'المقارنة في ${range.labelAr}: المصروفات $moneyAr عبر ${metricTargets.length} معاملة.',
        ),
        TxnType.income => (
          'Comparison for ${range.labelEn}: income is $moneyEn across ${metricTargets.length} transaction(s).',
          'المقارنة في ${range.labelAr}: الدخل $moneyAr عبر ${metricTargets.length} معاملة.',
        ),
        TxnType.transfer => (
          'Comparison for ${range.labelEn}: transfers are $moneyEn across ${metricTargets.length} transaction(s).',
          'المقارنة في ${range.labelAr}: التحويلات $moneyAr عبر ${metricTargets.length} معاملة.',
        ),
        null => (
          'Comparison for ${range.labelEn}: net is $netEn across ${metricTargets.length} transaction(s).',
          'المقارنة في ${range.labelAr}: الصافي $netAr عبر ${metricTargets.length} معاملة.',
        ),
      },
      AiAggregateMetric.list => (
        'Showing ${matched.length} transaction(s) for ${range.labelEn} (${spaceLabel.en}).',
        'عرض ${matched.length} معاملة لـ ${range.labelAr} (${spaceLabel.ar}).',
      ),
      _ => (
        'Total for ${range.labelEn} (${spaceLabel.en}): $moneyEn across ${metricTargets.length} transaction(s).',
        'الإجمالي في ${range.labelAr} (${spaceLabel.ar}): $moneyAr عبر ${metricTargets.length} معاملة.',
      ),
    };

    if (filter.dateRange == null) {
      msgEn = '$msgEn No period was specified; assumed ${range.labelEn}.';
      msgAr = '$msgAr لم تُحدد فترة؛ تم افتراض ${range.labelAr}.';
    }

    if (previousPeriodMinor != null) {
      final prevLabelEn = previousPeriodLabelEn ?? 'previous period';
      final prevLabelAr = previousPeriodLabelAr ?? 'الفترة السابقة';
      final prevValue = command.metric == AiAggregateMetric.count
          ? '$previousPeriodMinor'
          : formatMoney(previousPeriodMinor, currencyCode, locale: 'en_US');
      final prevValueAr = command.metric == AiAggregateMetric.count
          ? '$previousPeriodMinor'
          : formatMoney(previousPeriodMinor, currencyCode, locale: 'ar_EG');
      msgEn =
          '$msgEn Previous period ($prevLabelEn): $prevValue across ${previousPeriodCount ?? 0} transaction(s).';
      msgAr =
          '$msgAr الفترة السابقة ($prevLabelAr): $prevValueAr عبر ${previousPeriodCount ?? 0} معاملة.';
    }

    return AiExecutionResult(
      command: command,
      messageEn: msgEn,
      messageAr: msgAr,
      payload: AiAggregatePayload(
        metric: command.metric,
        currencyCode: currencyCode,
        periodLabelEn: range.labelEn,
        periodLabelAr: range.labelAr,
        periodStartDateKey: range.startDateKey,
        periodEndDateKey: range.endDateKey,
        spaceLabelEn: spaceLabel.en,
        spaceLabelAr: spaceLabel.ar,
        totalMinor: command.metric == AiAggregateMetric.compare
            ? displayMinor
            : totalTargetMinor,
        count: metricTargets.length,
        averageMinor: avgMinor,
        maxMinor: maxMinor,
        minMinor: minMinor,
        incomeMinor: incomeMinor,
        expenseMinor: expenseMinor,
        breakdown: breakdown,
        matchedTransactions: matched.take(25).toList(growable: false),
        accountBalances: const <AccountBalance>[],
        spaceSummaries: spaceSummaries,
        previousPeriodMinor: previousPeriodMinor,
        previousPeriodLabelEn: previousPeriodLabelEn,
        previousPeriodLabelAr: previousPeriodLabelAr,
        previousPeriodCount: previousPeriodCount,
      ),
    );
  }

  static AiExecutionResult _executeReport({
    required AiReportCommand command,
    required List<Txn> transactions,
    required List<Account> accounts,
    required List<Category> categories,
    required List<Space> spaces,
    required List<Budget> budgets,
    required String currencyCode,
    required DateTime now,
  }) {
    final range = command.dateRange ?? BilingualParser.defaultMonthRange(now);
    final spaceId = command.spaceId ?? 'all';
    final spaceLabel = _spaceLabels(spaceId, spaces);
    final sorted = _sortNewestFirst(transactions);

    final matched = filterTransactions(
      transactions: sorted,
      filter: AiTransactionFilter(
        spaceId: spaceId,
        dateRange: range,
        type: command.type,
        accountId: command.accountId,
        categoryId: command.categoryId,
        noteQuery: command.noteQuery,
        minAmountMinor: command.minAmountMinor,
        maxAmountMinor: command.maxAmountMinor,
      ),
      accounts: accounts,
      categories: categories,
    );

    var incomeMinor = 0;
    var expenseMinor = 0;
    var transferMinor = 0;
    final expenseByCat = <String, int>{};
    final incomeByCat = <String, int>{};

    for (final txn in matched) {
      switch (txn.type) {
        case TxnType.income:
          incomeMinor += txn.amountMinor;
          final key = txn.categoryId ?? 'uncategorized';
          incomeByCat[key] = (incomeByCat[key] ?? 0) + txn.amountMinor;
        case TxnType.expense:
          expenseMinor += txn.amountMinor;
          final key = txn.categoryId ?? 'uncategorized';
          expenseByCat[key] = (expenseByCat[key] ?? 0) + txn.amountMinor;
        case TxnType.transfer:
          transferMinor += txn.amountMinor;
      }
    }

    final categoriesById = <String, Category>{
      for (final c in categories) c.id: c,
    };

    List<CategoryTotal> toCategoryTotals(Map<String, int> map) {
      return map.entries
          .map(
            (e) => CategoryTotal(
              categoryId: e.key,
              amountMinor: e.value,
              category: categoriesById[e.key],
            ),
          )
          .toList()
        ..sort((a, b) => b.amountMinor.compareTo(a.amountMinor));
    }

    final spaceSummaries = _computeSpaceSummaries(
      transactions: sorted,
      spaces: spaces,
      range: range,
    );

    final targetMonthKey =
        range.monthKey ??
        (range.startDateKey != null
            ? monthKey(parseDateKey(range.startDateKey!))
            : monthKey(now));
    final hasFilters =
        command.categoryId != null ||
        command.accountId != null ||
        command.type != null;
    final budgetProgress = command.includeBudgets && !hasFilters
        ? FinanceService.budgetProgress(
            budgets: budgets,
            categories: categories,
            transactions: transactions,
            spaceId: spaceId,
            monthKey: targetMonthKey,
          )
        : const <BudgetProgress>[];

    int? prevIncome;
    int? prevExpense;
    String? prevLabelEn;
    String? prevLabelAr;
    if (command.includeComparison) {
      final prevRange =
          command.comparisonDateRange ?? _previousDateRange(range);
      if (prevRange != null) {
        prevLabelEn = prevRange.labelEn;
        prevLabelAr = prevRange.labelAr;
        final prevMatched = filterTransactions(
          transactions: sorted,
          filter: AiTransactionFilter(
            spaceId: spaceId,
            dateRange: prevRange,
            type: command.type,
            accountId: command.accountId,
            categoryId: command.categoryId,
            noteQuery: command.noteQuery,
            minAmountMinor: command.minAmountMinor,
            maxAmountMinor: command.maxAmountMinor,
          ),
          accounts: accounts,
          categories: categories,
        );
        var pi = 0;
        var pe = 0;
        for (final txn in prevMatched) {
          if (txn.type == TxnType.income) pi += txn.amountMinor;
          if (txn.type == TxnType.expense) pe += txn.amountMinor;
        }
        prevIncome = pi;
        prevExpense = pe;
      }
    }

    final periodBreakdown = _buildPeriodBreakdown(
      matched: matched,
      range: range,
      groupBy: command.groupBy,
    );

    final report = AiFinancialReport(
      periodLabelEn: range.labelEn,
      periodLabelAr: range.labelAr,
      periodStartDateKey: range.startDateKey,
      periodEndDateKey: range.endDateKey,
      spaceId: spaceId,
      spaceLabelEn: spaceLabel.en,
      spaceLabelAr: spaceLabel.ar,
      currencyCode: currencyCode,
      incomeMinor: incomeMinor,
      expenseMinor: expenseMinor,
      transferMinor: transferMinor,
      transactionCount: matched.length,
      spaceSummaries: spaceSummaries,
      topExpenseCategories: toCategoryTotals(expenseByCat).take(6).toList(),
      topIncomeCategories: toCategoryTotals(incomeByCat).take(4).toList(),
      accountBalances: FinanceService.accountBalances(accounts, transactions),
      budgetProgress: budgetProgress,
      transactions: matched,
      previousIncomeMinor: prevIncome,
      previousExpenseMinor: prevExpense,
      previousPeriodLabelEn: prevLabelEn,
      previousPeriodLabelAr: prevLabelAr,
      groupBy: command.groupBy,
      periodBreakdown: periodBreakdown,
    );

    final netEn = formatMoney(report.netMinor, currencyCode, locale: 'en_US');
    final netAr = formatMoney(report.netMinor, currencyCode, locale: 'ar_EG');
    final filterCategory = command.categoryId == null
        ? null
        : categories.where((c) => c.id == command.categoryId).firstOrNull;
    final filterAccount = command.accountId == null
        ? null
        : accounts.where((a) => a.id == command.accountId).firstOrNull;
    final filterPartsEn = <String>[
      if (command.type != null) command.type!.name,
      if (filterCategory != null) filterCategory.nameEn,
      if (filterAccount != null) filterAccount.nameEn,
    ];
    final filterPartsAr = <String>[
      if (command.type == TxnType.income) 'الدخل',
      if (command.type == TxnType.expense) 'المصروفات',
      if (command.type == TxnType.transfer) 'التحويلات',
      if (filterCategory != null) filterCategory.nameAr,
      if (filterAccount != null) filterAccount.nameAr,
    ];
    final filterEn = filterPartsEn.isEmpty
        ? ''
        : ' filtered by ${filterPartsEn.join(' / ')}';
    final filterAr = filterPartsAr.isEmpty
        ? ''
        : ' مصفى حسب ${filterPartsAr.join(' / ')}';
    final defaultNoteEn = command.dateRange == null
        ? ' No period was specified; assumed ${range.labelEn}.'
        : '';
    final defaultNoteAr = command.dateRange == null
        ? ' لم تُحدد فترة؛ تم افتراض ${range.labelAr}.'
        : '';

    return AiExecutionResult(
      command: command,
      messageEn:
          'Generated ${spaceLabel.en} report for ${range.labelEn}$filterEn (${matched.length} transactions, net $netEn).$defaultNoteEn',
      messageAr:
          'تم إنشاء تقرير ${spaceLabel.ar} لفترة ${range.labelAr}$filterAr (${matched.length} معاملة، الصافي $netAr).$defaultNoteAr',
      payload: AiReportPayload(report: report),
    );
  }

  static AiExecutionResult _executeHelp(AiHelpCommand command) {
    return AiExecutionResult(
      command: command,
      messageEn: 'I work 100% offline on your device. Try speaking or typing commands to add, remove, aggregate, or generate financial reports.',
      messageAr: 'أعمل محلياً بالكامل دون إنترنت. جرّب التحدث أو كتابة أوامر للإضافة أو الحذف أو الاستعلام أو إنشاء التقارير المالية.',
      payload: const AiHelpPayload(
        examplesEn: <String>[
          'Spent 150 on coffee for personal from cash',
          'Received 12000 business sales to bank yesterday',
          'Transfer 2000 from bank to cash',
          'Delete my last expense',
          'How much did I spend on business this month?',
          'Compare personal vs business this month',
          'Generate report for last month',
        ],
        examplesAr: <String>[
          'صرفت 150 على قهوة من الكاش شخصي',
          'استلمت 12000 مبيعات في البنك أمس للشغل',
          'حولت 2000 من البنك إلى الكاش',
          'احذف آخر مصروف',
          'صرفت كام في العمل هذا الشهر؟',
          'قارن بين الشخصي والعمل هذا الشهر',
          'اعمل تقرير الشهر الماضي',
        ],
      ),
    );
  }

  static List<Txn> filterTransactions({
    required List<Txn> transactions,
    required AiTransactionFilter filter,
    required List<Account> accounts,
    required List<Category> categories,
  }) {
    final categoriesById = <String, Category>{
      for (final c in categories) c.id: c,
    };
    final accountsById = <String, Account>{for (final a in accounts) a.id: a};
    final noteQueryNorm = filter.noteQuery == null
        ? ''
        : BilingualParser.normalize(filter.noteQuery!);

    return transactions
        .where((txn) {
          if (filter.spaceId != null &&
              filter.spaceId != 'all' &&
              txn.spaceId != filter.spaceId) {
            return false;
          }
          if (filter.type != null && txn.type != filter.type) {
            return false;
          }
          if (filter.categoryId != null &&
              txn.categoryId != filter.categoryId) {
            return false;
          }
          if (filter.accountId != null &&
              txn.accountId != filter.accountId &&
              txn.toAccountId != filter.accountId) {
            return false;
          }
          if (filter.dateRange != null &&
              !filter.dateRange!.matchesDateKey(txn.dateKey)) {
            return false;
          }
          if (filter.exactAmountMinor != null &&
              txn.amountMinor != filter.exactAmountMinor) {
            return false;
          }
          if (filter.minAmountMinor != null &&
              txn.amountMinor < filter.minAmountMinor!) {
            return false;
          }
          if (filter.maxAmountMinor != null &&
              txn.amountMinor > filter.maxAmountMinor!) {
            return false;
          }
          if (noteQueryNorm.isNotEmpty) {
            final cat = categoriesById[txn.categoryId];
            final acc = accountsById[txn.accountId];
            final haystack = BilingualParser.normalize(
              <String>[
                txn.note,
                cat?.nameEn ?? '',
                cat?.nameAr ?? '',
                acc?.nameEn ?? '',
                acc?.nameAr ?? '',
              ].join(' '),
            );
            if (!haystack.contains(noteQueryNorm)) {
              return false;
            }
          }
          return true;
        })
        .toList(growable: false);
  }

  static List<Txn> _sortNewestFirst(List<Txn> transactions) {
    return transactions.toList()..sort((a, b) {
      final byDate = b.dateKey.compareTo(a.dateKey);
      return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
    });
  }

  static AiDateRange? _previousDateRange(AiDateRange range) {
    return BilingualParser.previousRange(range);
  }

  static List<AiSpaceSummary> _computeSpaceSummaries({
    required List<Txn> transactions,
    required List<Space> spaces,
    required AiDateRange range,
  }) {
    return spaces
        .map((space) {
          var income = 0;
          var expense = 0;
          var count = 0;
          for (final txn in transactions) {
            if (txn.spaceId != space.id || !range.matchesDateKey(txn.dateKey)) {
              continue;
            }
            count++;
            if (txn.type == TxnType.income) {
              income += txn.amountMinor;
            } else if (txn.type == TxnType.expense) {
              expense += txn.amountMinor;
            }
          }
          return AiSpaceSummary(
            space: space,
            incomeMinor: income,
            expenseMinor: expense,
            count: count,
          );
        })
        .toList(growable: false);
  }

  static List<AiBreakdownItem> _buildBreakdown({
    required List<Txn> transactions,
    required AiGroupBy groupBy,
    required List<Account> accounts,
    required List<Category> categories,
    required List<Space> spaces,
  }) {
    final amounts = <String, int>{};
    final counts = <String, int>{};

    for (final txn in transactions) {
      final key = switch (groupBy) {
        AiGroupBy.category => txn.categoryId ?? 'uncategorized',
        AiGroupBy.space => txn.spaceId,
        AiGroupBy.account => txn.accountId,
        AiGroupBy.month =>
          txn.dateKey.length >= 7 ? txn.dateKey.substring(0, 7) : txn.dateKey,
        AiGroupBy.week => _periodBucketKeyForTxn(txn, AiGroupBy.week),
        AiGroupBy.quarter => _periodBucketKeyForTxn(txn, AiGroupBy.quarter),
        AiGroupBy.year => _periodBucketKeyForTxn(txn, AiGroupBy.year),
        AiGroupBy.day => txn.dateKey,
        AiGroupBy.none => txn.categoryId ?? 'uncategorized',
      };
      amounts[key] = (amounts[key] ?? 0) + txn.amountMinor;
      counts[key] = (counts[key] ?? 0) + 1;
    }

    final categoriesById = <String, Category>{
      for (final c in categories) c.id: c,
    };
    final accountsById = <String, Account>{for (final a in accounts) a.id: a};
    final spacesById = <String, Space>{for (final s in spaces) s.id: s};

    final items = amounts.entries.map((entry) {
      final id = entry.key;
      switch (groupBy) {
        case AiGroupBy.space:
          final s = spacesById[id];
          return AiBreakdownItem(
            id: id,
            labelEn: s?.nameEn ?? 'Other',
            labelAr: s?.nameAr ?? 'أخرى',
            amountMinor: entry.value,
            count: counts[id] ?? 0,
            colorValue: s?.color,
            iconKey: s?.iconKey,
          );
        case AiGroupBy.account:
          final a = accountsById[id];
          return AiBreakdownItem(
            id: id,
            labelEn: a?.nameEn ?? 'Account',
            labelAr: a?.nameAr ?? 'حساب',
            amountMinor: entry.value,
            count: counts[id] ?? 0,
            colorValue: a?.color,
            iconKey: a?.iconKey,
          );
        case AiGroupBy.month:
          return AiBreakdownItem(
            id: id,
            labelEn: formatMonthKey(id, 'en'),
            labelAr: formatMonthKey(id, 'ar'),
            amountMinor: entry.value,
            count: counts[id] ?? 0,
          );
        case AiGroupBy.day:
          return AiBreakdownItem(
            id: id,
            labelEn: formatDateKey(id, 'en'),
            labelAr: formatDateKey(id, 'ar'),
            amountMinor: entry.value,
            count: counts[id] ?? 0,
          );
        case AiGroupBy.week:
          final meta = _periodBucketMeta(id, AiGroupBy.week);
          return AiBreakdownItem(
            id: id,
            labelEn: meta.labelEn,
            labelAr: meta.labelAr,
            amountMinor: entry.value,
            count: counts[id] ?? 0,
          );
        case AiGroupBy.quarter:
          final meta = _periodBucketMeta(id, AiGroupBy.quarter);
          return AiBreakdownItem(
            id: id,
            labelEn: meta.labelEn,
            labelAr: meta.labelAr,
            amountMinor: entry.value,
            count: counts[id] ?? 0,
          );
        case AiGroupBy.year:
          return AiBreakdownItem(
            id: id,
            labelEn: id,
            labelAr: id,
            amountMinor: entry.value,
            count: counts[id] ?? 0,
          );
        case AiGroupBy.category:
        case AiGroupBy.none:
          final c = categoriesById[id];
          return AiBreakdownItem(
            id: id,
            labelEn: c?.nameEn ?? 'Uncategorized',
            labelAr: c?.nameAr ?? 'بدون فئة',
            amountMinor: entry.value,
            count: counts[id] ?? 0,
            colorValue: c?.color,
            iconKey: c?.iconKey,
          );
      }
    }).toList();
    if (_isTimeGroup(groupBy)) {
      items.sort((a, b) => a.id.compareTo(b.id));
    } else {
      items.sort((a, b) => b.amountMinor.compareTo(a.amountMinor));
    }

    return items;
  }

  static bool _isTimeGroup(AiGroupBy groupBy) {
    return groupBy == AiGroupBy.day ||
        groupBy == AiGroupBy.week ||
        groupBy == AiGroupBy.month ||
        groupBy == AiGroupBy.quarter ||
        groupBy == AiGroupBy.year;
  }

  static DateTime _startOfWeekDate(DateTime date) {
    final diff = date.weekday - DateTime.monday;
    return DateTime(date.year, date.month, date.day - diff);
  }

  static String _periodBucketKeyForTxn(Txn txn, AiGroupBy groupBy) {
    final date = parseDateKey(txn.dateKey);
    return switch (groupBy) {
      AiGroupBy.day => txn.dateKey,
      AiGroupBy.week => dateKey(_startOfWeekDate(date)),
      AiGroupBy.month => monthKey(date),
      AiGroupBy.quarter => '${date.year}-Q${((date.month - 1) ~/ 3) + 1}',
      AiGroupBy.year => '${date.year}',
      _ => txn.dateKey,
    };
  }

  static ({String key, String labelEn, String labelAr}) _periodBucketMeta(
    String key,
    AiGroupBy groupBy,
  ) {
    switch (groupBy) {
      case AiGroupBy.day:
        return (
          key: key,
          labelEn: formatDateKey(key, 'en'),
          labelAr: formatDateKey(key, 'ar'),
        );
      case AiGroupBy.week:
        return (
          key: key,
          labelEn: 'Week of ${formatDateKey(key, 'en')}',
          labelAr: 'أسبوع ${formatDateKey(key, 'ar')}',
        );
      case AiGroupBy.month:
        return (
          key: key,
          labelEn: formatMonthKey(key, 'en'),
          labelAr: formatMonthKey(key, 'ar'),
        );
      case AiGroupBy.quarter:
        final parts = key.split('-Q');
        if (parts.length == 2) {
          return (
            key: key,
            labelEn: 'Q${parts[1]} ${parts[0]}',
            labelAr: 'الربع ${parts[1]} ${parts[0]}',
          );
        }
        return (key: key, labelEn: key, labelAr: key);
      case AiGroupBy.year:
        return (key: key, labelEn: key, labelAr: key);
      default:
        return (key: key, labelEn: key, labelAr: key);
    }
  }

  static List<({String key, String labelEn, String labelAr})> _periodBucketKeys(
    AiDateRange range,
    AiGroupBy groupBy,
  ) {
    if (!_isTimeGroup(groupBy) ||
        range.startDateKey == null ||
        range.endDateKey == null) {
      return const [];
    }
    final start = parseDateKey(range.startDateKey!);
    final end = parseDateKey(range.endDateKey!);
    if (start.isAfter(end)) {
      return const [];
    }
    final keys = <String>[];
    switch (groupBy) {
      case AiGroupBy.day:
        var day = start;
        while (!day.isAfter(end) && keys.length <= 400) {
          keys.add(dateKey(day));
          day = addDays(day, 1);
        }
      case AiGroupBy.week:
        var week = _startOfWeekDate(start);
        final lastWeek = _startOfWeekDate(end);
        while (!week.isAfter(lastWeek) && keys.length <= 120) {
          keys.add(dateKey(week));
          week = addDays(week, 7);
        }
      case AiGroupBy.month:
        var year = start.year;
        var month = start.month;
        while ((year < end.year || (year == end.year && month <= end.month)) &&
            keys.length <= 120) {
          keys.add('$year-${month.toString().padLeft(2, '0')}');
          month++;
          if (month > 12) {
            month = 1;
            year++;
          }
        }
      case AiGroupBy.quarter:
        var year = start.year;
        var quarter = ((start.month - 1) ~/ 3) + 1;
        final endQuarter = ((end.month - 1) ~/ 3) + 1;
        while ((year < end.year ||
                (year == end.year && quarter <= endQuarter)) &&
            keys.length <= 80) {
          keys.add('$year-Q$quarter');
          quarter++;
          if (quarter > 4) {
            quarter = 1;
            year++;
          }
        }
      case AiGroupBy.year:
        for (
          var year = start.year;
          year <= end.year && keys.length <= 40;
          year++
        ) {
          keys.add('$year');
        }
      default:
        break;
    }
    return keys.map((key) => _periodBucketMeta(key, groupBy)).toList();
  }

  static List<AiPeriodBreakdown> _buildPeriodBreakdown({
    required List<Txn> matched,
    required AiDateRange range,
    required AiGroupBy groupBy,
  }) {
    if (!_isTimeGroup(groupBy)) {
      return const <AiPeriodBreakdown>[];
    }
    final income = <String, int>{};
    final expense = <String, int>{};
    final transfer = <String, int>{};
    final counts = <String, int>{};
    final keys = <String>{
      for (final item in _periodBucketKeys(range, groupBy)) item.key,
    };
    for (final txn in matched) {
      final key = _periodBucketKeyForTxn(txn, groupBy);
      keys.add(key);
      switch (txn.type) {
        case TxnType.income:
          income[key] = (income[key] ?? 0) + txn.amountMinor;
        case TxnType.expense:
          expense[key] = (expense[key] ?? 0) + txn.amountMinor;
        case TxnType.transfer:
          transfer[key] = (transfer[key] ?? 0) + txn.amountMinor;
      }
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final sorted = keys.toList()..sort();
    return sorted
        .map((key) {
          final meta = _periodBucketMeta(key, groupBy);
          return AiPeriodBreakdown(
            bucketKey: key,
            labelEn: meta.labelEn,
            labelAr: meta.labelAr,
            incomeMinor: income[key] ?? 0,
            expenseMinor: expense[key] ?? 0,
            transferMinor: transfer[key] ?? 0,
            count: counts[key] ?? 0,
          );
        })
        .toList(growable: false);
  }

  static ({String en, String ar}) _spaceLabels(
    String spaceId,
    List<Space> spaces,
  ) {
    if (spaceId == 'all') {
      return (en: 'All spaces', ar: 'كل المساحات');
    }
    final space = spaces.where((s) => s.id == spaceId).firstOrNull;
    if (space == null) {
      return (en: 'All spaces', ar: 'كل المساحات');
    }
    return (en: space.nameEn, ar: space.nameAr);
  }

  /// Formats a concise plain-text / Markdown report suitable for offline
  /// sharing or saving to device storage.
  static String formatReportText(
    AiFinancialReport report, {
    required String locale,
  }) {
    final isAr = locale == 'ar';
    final fmtLocale = isAr ? 'ar_EG' : 'en_US';
    final buf = StringBuffer();
    final period = report.localizedPeriod(locale);
    final space = report.localizedSpace(locale);
    final bounds =
        report.periodStartDateKey != null && report.periodEndDateKey != null
        ? ' (${report.periodStartDateKey} - ${report.periodEndDateKey})'
        : '';

    buf.writeln(
      isAr ? '# تقرير فهيم افندي المالي' : '# Fahim Afandi Financial Report',
    );
    buf.writeln('${isAr ? 'الفترة' : 'Period'}: $period$bounds');
    buf.writeln('${isAr ? 'المساحة' : 'Space'}: $space');
    buf.writeln(
      '${isAr ? 'المعاملات' : 'Transactions'}: ${report.transactionCount}',
    );
    buf.writeln('');
    buf.writeln(
      '- ${isAr ? 'إجمالي الدخل' : 'Total Income'}: ${formatMoney(report.incomeMinor, report.currencyCode, locale: fmtLocale)}',
    );
    buf.writeln(
      '- ${isAr ? 'إجمالي المصروفات' : 'Total Expenses'}: ${formatMoney(report.expenseMinor, report.currencyCode, locale: fmtLocale)}',
    );
    buf.writeln(
      '- ${isAr ? 'الصافي' : 'Net Result'}: ${formatMoney(report.netMinor, report.currencyCode, locale: fmtLocale)}',
    );

    if (report.periodBreakdown.isNotEmpty) {
      buf.writeln('');
      buf.writeln(isAr ? '## تفصيل الفترة' : '## Period Breakdown');
      for (final bucket in report.periodBreakdown) {
        buf.writeln(
          '- ${bucket.localizedLabel(locale)}: '
          '${isAr ? 'دخل' : 'Income'} ${formatMoney(bucket.incomeMinor, report.currencyCode, locale: fmtLocale)} | '
          '${isAr ? 'مصروفات' : 'Expenses'} ${formatMoney(bucket.expenseMinor, report.currencyCode, locale: fmtLocale)} | '
          '${isAr ? 'صافي' : 'Net'} ${formatMoney(bucket.netMinor, report.currencyCode, locale: fmtLocale)}'
          ' (${bucket.count})',
        );
      }
    }

    if (report.previousIncomeMinor != null ||
        report.previousExpenseMinor != null) {
      final prevIncome = report.previousIncomeMinor ?? 0;
      final prevExpense = report.previousExpenseMinor ?? 0;
      final prevLabel =
          report.localizedPreviousPeriod(locale) ??
          (isAr ? 'الفترة السابقة' : 'Previous period');
      buf.writeln('');
      buf.writeln(
        isAr
            ? '## الفترة السابقة ($prevLabel)'
            : '## Previous period ($prevLabel)',
      );
      buf.writeln(
        '- ${isAr ? 'الدخل' : 'Income'}: ${formatMoney(prevIncome, report.currencyCode, locale: fmtLocale)}',
      );
      buf.writeln(
        '- ${isAr ? 'المصروفات' : 'Expenses'}: ${formatMoney(prevExpense, report.currencyCode, locale: fmtLocale)}',
      );
      buf.writeln(
        '- ${isAr ? 'الصافي' : 'Net'}: ${formatMoney(prevIncome - prevExpense, report.currencyCode, locale: fmtLocale)}',
      );
    }

    if (report.spaceSummaries.isNotEmpty && report.spaceId == 'all') {
      buf.writeln('');
      buf.writeln(isAr ? '## حسب المساحة' : '## By Space');
      for (final s in report.spaceSummaries) {
        buf.writeln(
          '- ${s.space.localizedName(locale)}: '
          '${isAr ? 'دخل' : 'Income'} ${formatMoney(s.incomeMinor, report.currencyCode, locale: fmtLocale)} | '
          '${isAr ? 'مصروفات' : 'Expenses'} ${formatMoney(s.expenseMinor, report.currencyCode, locale: fmtLocale)} | '
          '${isAr ? 'صافي' : 'Net'} ${formatMoney(s.netMinor, report.currencyCode, locale: fmtLocale)}',
        );
      }
    }

    if (report.topExpenseCategories.isNotEmpty) {
      buf.writeln('');
      buf.writeln(isAr ? '## أعلى فئات الإنفاق' : '## Top Expense Categories');
      for (final cat in report.topExpenseCategories) {
        final name =
            cat.category?.localizedName(locale) ??
            (isAr ? 'بدون فئة' : 'Uncategorized');
        buf.writeln(
          '- $name: ${formatMoney(cat.amountMinor, report.currencyCode, locale: fmtLocale)}',
        );
      }
    }

    if (report.accountBalances.isNotEmpty) {
      buf.writeln('');
      buf.writeln(isAr ? '## أرصدة الحسابات' : '## Account Balances');
      for (final acc in report.accountBalances) {
        buf.writeln(
          '- ${acc.account.localizedName(locale)}: ${formatMoney(acc.balanceMinor, acc.account.currencyCode, locale: fmtLocale)}',
        );
      }
    }

    return buf.toString().trim();
  }
}
