import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rofin/core/ai/ai_models.dart';
import 'package:rofin/core/ai/built_in_nlu_engine.dart';
import 'package:rofin/core/ai/financial_query_executor.dart';
import 'package:rofin/core/ai/offline_voice_service.dart';
import 'package:rofin/core/database/seed_service.dart';
import 'package:rofin/core/models/budget.dart';
import 'package:rofin/core/models/enums.dart';
import 'package:rofin/core/models/txn.dart';

Txn _txn({
  required String id,
  required TxnType type,
  required int amountMinor,
  String accountId = 'account_cash',
  String? toAccountId,
  String spaceId = 'space_personal',
  String? categoryId,
  String dateKey = '2026-12-05',
  String note = '',
}) {
  final now = DateTime(2026, 12, 5, 10, 0);
  return Txn(
    id: id,
    type: type,
    amountMinor: amountMinor,
    dateKey: dateKey,
    accountId: accountId,
    spaceId: spaceId,
    categoryId: categoryId,
    toAccountId: toAccountId,
    note: note,
    createdAt: now,
    updatedAt: now,
  );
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

  final sampleTxns = <Txn>[
    _txn(
      id: 't1',
      type: TxnType.income,
      amountMinor: 1000000,
      accountId: 'account_bank',
      spaceId: 'space_personal',
      categoryId: 'cat_salary',
      dateKey: '2026-12-01',
      note: 'Monthly salary',
    ),
    _txn(
      id: 't2',
      type: TxnType.expense,
      amountMinor: 25000,
      accountId: 'account_cash',
      spaceId: 'space_personal',
      categoryId: 'cat_groceries',
      dateKey: '2026-12-03',
      note: 'Supermarket',
    ),
    _txn(
      id: 't3',
      type: TxnType.income,
      amountMinor: 500000,
      accountId: 'account_bank',
      spaceId: 'space_business',
      categoryId: 'cat_sales',
      dateKey: '2026-12-04',
      note: 'Store sales',
    ),
    _txn(
      id: 't4',
      type: TxnType.expense,
      amountMinor: 120000,
      accountId: 'account_bank',
      spaceId: 'space_business',
      categoryId: 'cat_supplies',
      dateKey: '2026-12-06',
      note: 'Packaging supplies',
    ),
    _txn(
      id: 't5',
      type: TxnType.transfer,
      amountMinor: 100000,
      accountId: 'account_bank',
      toAccountId: 'account_cash',
      spaceId: 'space_personal',
      dateKey: '2026-12-07',
      note: 'ATM withdrawal',
    ),
  ];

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

  test('executes aggregate sum & breakdown for business expenses', () async {
    final cmd = await engine.parse(
      input: 'Total business expenses this month',
      context: context,
    );
    final result = FinancialQueryExecutor.execute(
      command: cmd,
      transactions: sampleTxns,
      accounts: accounts,
      categories: categories,
      spaces: spaces,
      budgets: const <Budget>[],
      currencyCode: 'EGP',
      now: now,
    );

    final payload = result.payload as AiAggregatePayload;
    expect(payload.totalMinor, 120000);
    expect(payload.count, 1);
    expect(payload.breakdown.first.id, 'cat_supplies');
  });

  test('executes personal vs business comparison report', () async {
    final cmd = await engine.parse(
      input: 'Generate report for this month',
      context: context,
    );
    final result = FinancialQueryExecutor.execute(
      command: cmd,
      transactions: sampleTxns,
      accounts: accounts,
      categories: categories,
      spaces: spaces,
      budgets: const <Budget>[],
      currencyCode: 'EGP',
      now: now,
    );

    final payload = result.payload as AiReportPayload;
    final report = payload.report;
    expect(report.incomeMinor, 1500000);
    expect(report.expenseMinor, 145000);
    expect(report.netMinor, 1355000);
    expect(report.transferMinor, 100000);
    expect(report.spaceSummaries.length, 2);

    final markdown = FinancialQueryExecutor.formatReportText(report, locale: 'en');
    expect(markdown, contains('Fahim Afandi Financial Report'));
    expect(markdown, contains('Personal'));
    expect(markdown, contains('Business'));
  });

  test('executes account balance query accurately with transfers', () async {
    final cmd = await engine.parse(
      input: 'What are my account balances?',
      context: context,
    );
    final result = FinancialQueryExecutor.execute(
      command: cmd,
      transactions: sampleTxns,
      accounts: accounts,
      categories: categories,
      spaces: spaces,
      budgets: const <Budget>[],
      currencyCode: 'EGP',
      now: now,
    );

    final payload = result.payload as AiAggregatePayload;
    // Total net income - expense = 1,500,000 - 145,000 = 1,355,000 (transfer cancels across accounts)
    expect(payload.totalMinor, 1355000);
  });

  test('executes remove preview selecting latest matching transaction', () async {
    final cmd = await engine.parse(
      input: 'Delete my last expense',
      context: context,
    );
    final result = FinancialQueryExecutor.execute(
      command: cmd,
      transactions: sampleTxns,
      accounts: accounts,
      categories: categories,
      spaces: spaces,
      budgets: const <Budget>[],
      currencyCode: 'EGP',
      now: now,
    );

    final payload = result.payload as AiPendingRemovePayload;
    expect(payload.matches.length, 1);
    expect(payload.matches.first.id, 't4');
  });

  test('pcm16ToFloat32 normalizes 16-bit little endian PCM samples', () {
    final bytes = Uint8List.fromList(<int>[
      0x00, 0x00, // 0
      0xFF, 0x7F, // 32767
      0x00, 0x80, // -32768
    ]);
    final floats = pcm16ToFloat32(bytes);
    expect(floats.length, 3);
    expect(floats[0], closeTo(0.0, 1e-6));
    expect(floats[1], closeTo(32767 / 32768.0, 1e-5));
    expect(floats[2], closeTo(-1.0, 1e-6));
  });
}
