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
    final toAccount =
        accounts.where((a) => a.id == draft.toAccountId).firstOrNull;
    final category =
        categories.where((c) => c.id == draft.categoryId).firstOrNull;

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
    final range =
        filter.dateRange ?? BilingualParser.defaultMonthRange(now);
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
        messageEn: 'Total balance across ${filteredBalances.length} account(s): $totalEn.',
        messageAr: 'إجمالي الرصيد في ${filteredBalances.length} حساب: $totalAr.',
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
    if (command.comparePreviousPeriod && range.monthKey != null) {
      final prevMonth = shiftMonthKey(range.monthKey!, -1);
      final prevFilter = AiTransactionFilter(
        type: filter.type,
        spaceId: filter.spaceId,
        categoryId: filter.categoryId,
        accountId: filter.accountId,
        dateRange: AiDateRange(
          startDateKey: '$prevMonth-01',
          endDateKey: dateKey(endOfMonth(parseMonthKey(prevMonth))),
          labelEn: formatMonthKey(prevMonth, 'en'),
          labelAr: formatMonthKey(prevMonth, 'ar'),
          monthKey: prevMonth,
        ),
      );
      final prevMatches = filterTransactions(
        transactions: sorted,
        filter: prevFilter,
        accounts: accounts,
        categories: categories,
      );
      previousPeriodMinor = prevMatches
          .where((t) => filter.type != null || t.type != TxnType.transfer)
          .fold<int>(0, (s, t) => s + t.amountMinor);
    }

    final netMinor = incomeMinor - expenseMinor;
    final displayMinor = switch (command.metric) {
      AiAggregateMetric.net => netMinor,
      AiAggregateMetric.average => avgMinor,
      AiAggregateMetric.max => maxMinor,
      AiAggregateMetric.min => minMinor,
      _ => totalTargetMinor,
    };

    final moneyEn = formatMoney(displayMinor, currencyCode, locale: 'en_US');
    final moneyAr = formatMoney(displayMinor, currencyCode, locale: 'ar_EG');
    final netEn = formatMoney(netMinor, currencyCode, locale: 'en_US');
    final netAr = formatMoney(netMinor, currencyCode, locale: 'ar_EG');

    final (msgEn, msgAr) = switch (command.metric) {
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
      AiAggregateMetric.compare => (
          'Comparison for ${range.labelEn}: net is $netEn across ${metricTargets.length} transaction(s).',
          'المقارنة في ${range.labelAr}: الصافي $netAr عبر ${metricTargets.length} معاملة.',
        ),
      AiAggregateMetric.list => (
          'Showing ${matched.length} transaction(s) for ${range.labelEn} (${spaceLabel.en}).',
          'عرض ${matched.length} معاملة لـ ${range.labelAr} (${spaceLabel.ar}).',
        ),
      _ => (
          'Total for ${range.labelEn} (${spaceLabel.en}): $moneyEn across ${metricTargets.length} transaction(s).',
          'الإجمالي في ${range.labelAr} (${spaceLabel.ar}): $moneyAr عبر ${metricTargets.length} معاملة.',
        ),
    };

    return AiExecutionResult(
      command: command,
      messageEn: msgEn,
      messageAr: msgAr,
      payload: AiAggregatePayload(
        metric: command.metric,
        currencyCode: currencyCode,
        periodLabelEn: range.labelEn,
        periodLabelAr: range.labelAr,
        spaceLabelEn: spaceLabel.en,
        spaceLabelAr: spaceLabel.ar,
        totalMinor: totalTargetMinor,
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
    final range =
        command.dateRange ?? BilingualParser.defaultMonthRange(now);
    final spaceId = command.spaceId ?? 'all';
    final spaceLabel = _spaceLabels(spaceId, spaces);
    final sorted = _sortNewestFirst(transactions);

    final matched = filterTransactions(
      transactions: sorted,
      filter: AiTransactionFilter(
        spaceId: spaceId,
        dateRange: range,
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

    final targetMonthKey = range.monthKey ?? monthKey(now);
    final budgetProgress = command.includeBudgets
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
    if (command.includeComparison && range.monthKey != null) {
      final prevMonth = shiftMonthKey(range.monthKey!, -1);
      final prevTotals = FinanceService.monthTotals(
        transactions,
        spaceId: spaceId,
        monthKey: prevMonth,
      );
      prevIncome = prevTotals.incomeMinor;
      prevExpense = prevTotals.expenseMinor;
    }

    final report = AiFinancialReport(
      periodLabelEn: range.labelEn,
      periodLabelAr: range.labelAr,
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
    );

    final netEn =
        formatMoney(report.netMinor, currencyCode, locale: 'en_US');
    final netAr =
        formatMoney(report.netMinor, currencyCode, locale: 'ar_EG');

    return AiExecutionResult(
      command: command,
      messageEn:
          'Generated ${spaceLabel.en} report for ${range.labelEn} (${matched.length} transactions, net $netEn).',
      messageAr:
          'تم إنشاء تقرير ${spaceLabel.ar} لفترة ${range.labelAr} (${matched.length} معاملة، الصافي $netAr).',
      payload: AiReportPayload(report: report),
    );
  }

  static AiExecutionResult _executeHelp(AiHelpCommand command) {
    return AiExecutionResult(
      command: command,
      messageEn:
          'I work 100% offline on your device. Try speaking or typing commands to add, remove, aggregate, or generate financial reports.',
      messageAr:
          'أعمل محلياً بالكامل دون إنترنت. جرّب التحدث أو كتابة أوامر للإضافة أو الحذف أو الاستعلام أو إنشاء التقارير المالية.',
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
    final accountsById = <String, Account>{
      for (final a in accounts) a.id: a,
    };
    final noteQueryNorm = filter.noteQuery == null
        ? ''
        : BilingualParser.normalize(filter.noteQuery!);

    return transactions.where((txn) {
      if (filter.spaceId != null &&
          filter.spaceId != 'all' &&
          txn.spaceId != filter.spaceId) {
        return false;
      }
      if (filter.type != null && txn.type != filter.type) {
        return false;
      }
      if (filter.categoryId != null && txn.categoryId != filter.categoryId) {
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
        final haystack = BilingualParser.normalize(<String>[
          txn.note,
          cat?.nameEn ?? '',
          cat?.nameAr ?? '',
          acc?.nameEn ?? '',
          acc?.nameAr ?? '',
        ].join(' '));
        if (!haystack.contains(noteQueryNorm)) {
          return false;
        }
      }
      return true;
    }).toList(growable: false);
  }

  static List<Txn> _sortNewestFirst(List<Txn> transactions) {
    return transactions.toList()
      ..sort((a, b) {
        final byDate = b.dateKey.compareTo(a.dateKey);
        return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
      });
  }

  static List<AiSpaceSummary> _computeSpaceSummaries({
    required List<Txn> transactions,
    required List<Space> spaces,
    required AiDateRange range,
  }) {
    return spaces.map((space) {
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
    }).toList(growable: false);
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
        AiGroupBy.month => txn.dateKey.length >= 7
            ? txn.dateKey.substring(0, 7)
            : txn.dateKey,
        AiGroupBy.day => txn.dateKey,
        AiGroupBy.none => txn.categoryId ?? 'uncategorized',
      };
      amounts[key] = (amounts[key] ?? 0) + txn.amountMinor;
      counts[key] = (counts[key] ?? 0) + 1;
    }

    final categoriesById = <String, Category>{
      for (final c in categories) c.id: c,
    };
    final accountsById = <String, Account>{
      for (final a in accounts) a.id: a,
    };
    final spacesById = <String, Space>{
      for (final s in spaces) s.id: s,
    };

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
    }).toList()
      ..sort((a, b) => b.amountMinor.compareTo(a.amountMinor));

    return items;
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

    buf.writeln(isAr ? '# تقرير روفن المالي' : '# Rofin Financial Report');
    buf.writeln('${isAr ? 'الفترة' : 'Period'}: $period');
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
        final name = cat.category?.localizedName(locale) ??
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
