import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ai/ai_models.dart';
import '../../core/ai/financial_query_executor.dart';
import '../../core/models/enums.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/csv_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_icons.dart';
import '../../core/utils/currency.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/category_avatar.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/transaction_tile.dart';
import 'assistant_controller.dart';
import 'quick_assistant_controller.dart';

void _pushTransaction(BuildContext context, String id) {
  if (QuickAssistantScope.isActive(context)) {
    return;
  }
  context.push('/transaction/$id');
}

class AssistantAddPreviewCard extends ConsumerStatefulWidget {
  const AssistantAddPreviewCard({
    super.key,
    required this.message,
    this.showEditForm = true,
  });

  final AssistantMessage message;
  final bool showEditForm;

  @override
  ConsumerState<AssistantAddPreviewCard> createState() =>
      _AssistantAddPreviewCardState();
}

class _AssistantAddPreviewCardState
    extends ConsumerState<AssistantAddPreviewCard> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    final draft = widget.message.editableDraft;
    final currencyCode = ref.read(currencyCodeProvider);
    _amountController = TextEditingController(
      text: draft?.amountMinor != null
          ? amountToInput(draft!.amountMinor!, currencyCode)
          : '',
    );
    _noteController = TextEditingController(text: draft?.note ?? '');
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = context.localeCode;
    final theme = Theme.of(context);
    final currencyCode = ref.watch(currencyCodeProvider);
    final spaces = ref.watch(sortedSpacesProvider);
    final accounts = ref.watch(sortedAccountsProvider);
    final categories = ref.watch(sortedCategoriesProvider);

    final draft = widget.message.editableDraft;
    if (draft == null) {
      return const SizedBox.shrink();
    }

    final status = widget.message.mutationStatus;
    final controller = ref.read(assistantProvider.notifier);

    if (status == AssistantMutationStatus.cancelled) {
      return _StatusNotice(
        icon: Icons.cancel_outlined,
        label: l10n.assistantCancelled,
        color: theme.colorScheme.onSurfaceVariant,
      );
    }

    if (status == AssistantMutationStatus.committed &&
        widget.message.savedTxn != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    Icons.check_circle,
                    size: 20,
                    color: AppColors.incomeFor(theme.brightness),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.assistantSavedConfirmed,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: AppColors.incomeFor(theme.brightness),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await controller.undoSavedAdd(widget.message.id);
                      if (context.mounted) {
                        showAppSnack(context, l10n.assistantUndone);
                      }
                    },
                    icon: const Icon(Icons.undo, size: 18),
                    label: Text(l10n.assistantUndo),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TransactionTile(
                txn: widget.message.savedTxn!,
                showSpace: true,
                onTap: () =>
                    _pushTransaction(context, widget.message.savedTxn!.id),
              ),
            ],
          ),
        ),
      );
    }

    final selectedSpace = spaces
        .where((s) => s.id == draft.spaceId)
        .firstOrNull;
    final spaceKind = selectedSpace?.kind ?? SpaceKind.personal;
    final filteredCategories = categories
        .where(
          (c) =>
              c.kind ==
                  (draft.type == TxnType.income
                      ? CategoryKind.income
                      : CategoryKind.expense) &&
              c.appliesTo(spaceKind),
        )
        .toList(growable: false);
    final validCategoryId =
        filteredCategories.any((c) => c.id == draft.categoryId)
        ? draft.categoryId
        : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SegmentedButton<TxnType>(
              showSelectedIcon: false,
              segments: <ButtonSegment<TxnType>>[
                ButtonSegment<TxnType>(
                  value: TxnType.expense,
                  label: Text(l10n.expenseShort),
                ),
                ButtonSegment<TxnType>(
                  value: TxnType.income,
                  label: Text(l10n.incomeShort),
                ),
                ButtonSegment<TxnType>(
                  value: TxnType.transfer,
                  label: Text(l10n.transferShort),
                ),
              ],
              selected: <TxnType>{draft.type},
              onSelectionChanged: (sel) {
                final nextType = sel.first;
                controller.updatePendingAddDraft(
                  widget.message.id,
                  draft.copyWith(
                    type: nextType,
                    clearCategory: nextType == TxnType.transfer,
                    clearToAccount: nextType != TxnType.transfer,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,٠-٩۰-۹]')),
              ],
              decoration: InputDecoration(
                labelText: l10n.amount,
                prefixText: '${currencySymbol(currencyCode)}  ',
              ),
              onChanged: (value) {
                final minor = parseMoneyToMinor(value, currencyCode);
                controller.updatePendingAddDraft(
                  widget.message.id,
                  draft.copyWith(
                    amountMinor: minor,
                    clearAmount: minor == null,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final space in spaces)
                  ChoiceChip(
                    avatar: Icon(
                      space.kind == SpaceKind.business
                          ? Icons.storefront_outlined
                          : Icons.person_outline,
                      size: 16,
                    ),
                    label: Text(space.localizedName(locale)),
                    selected: draft.spaceId == space.id,
                    onSelected: (_) => controller.updatePendingAddDraft(
                      widget.message.id,
                      draft.copyWith(spaceId: space.id),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey<String>(
                      'acc_${widget.message.id}_${draft.accountId}',
                    ),
                    initialValue: accounts.any((a) => a.id == draft.accountId)
                        ? draft.accountId
                        : null,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: draft.type == TxnType.transfer
                          ? l10n.fromAccount
                          : l10n.account,
                    ),
                    items: <DropdownMenuItem<String>>[
                      for (final account in accounts)
                        DropdownMenuItem<String>(
                          value: account.id,
                          child: Text(
                            account.localizedName(locale),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        controller.updatePendingAddDraft(
                          widget.message.id,
                          draft.copyWith(accountId: value),
                        );
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                if (draft.type == TxnType.transfer)
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey<String>(
                        'to_${widget.message.id}_${draft.toAccountId}',
                      ),
                      initialValue:
                          accounts.any((a) => a.id == draft.toAccountId)
                          ? draft.toAccountId
                          : null,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: l10n.toAccount),
                      items: <DropdownMenuItem<String>>[
                        for (final account in accounts)
                          DropdownMenuItem<String>(
                            value: account.id,
                            child: Text(
                              account.localizedName(locale),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          controller.updatePendingAddDraft(
                            widget.message.id,
                            draft.copyWith(toAccountId: value),
                          );
                        }
                      },
                    ),
                  )
                else
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey<String>(
                        'cat_${widget.message.id}_${draft.type.name}_$spaceKind',
                      ),
                      initialValue: validCategoryId ?? '',
                      isExpanded: true,
                      decoration: InputDecoration(labelText: l10n.category),
                      items: <DropdownMenuItem<String>>[
                        DropdownMenuItem<String>(
                          value: '',
                          child: Text(l10n.none),
                        ),
                        for (final cat in filteredCategories)
                          DropdownMenuItem<String>(
                            value: cat.id,
                            child: Text(
                              cat.localizedName(locale),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) => controller.updatePendingAddDraft(
                        widget.message.id,
                        draft.copyWith(
                          categoryId: value,
                          clearCategory: value == null || value.isEmpty,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _noteController,
                    decoration: InputDecoration(labelText: l10n.note),
                    onChanged: (value) => controller.updatePendingAddDraft(
                      widget.message.id,
                      draft.copyWith(note: value),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ActionChip(
                  avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(formatDateKey(draft.dateKey, locale)),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: parseDateKey(draft.dateKey),
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      controller.updatePendingAddDraft(
                        widget.message.id,
                        draft.copyWith(dateKey: dateKey(picked)),
                      );
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () async {
                if (!draft.isComplete) {
                  showAppSnack(context, l10n.assistantInvalidDraftAmount);
                  return;
                }
                final ok = await controller.confirmPendingAdd(
                  widget.message.id,
                );
                if (ok && context.mounted) {
                  showAppSnack(context, l10n.transactionSaved);
                }
              },
              icon: const Icon(Icons.check),
              label: Text(l10n.assistantConfirmSave),
            ),
            const SizedBox(height: 8),
            if (widget.showEditForm)
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          context.push('/transaction/new', extra: draft),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(l10n.assistantEditForm),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () =>
                        controller.cancelPendingMutation(widget.message.id),
                    child: Text(l10n.cancel),
                  ),
                ],
              )
            else
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () =>
                      controller.cancelPendingMutation(widget.message.id),
                  child: Text(l10n.cancel),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class AssistantRemovePreviewCard extends ConsumerStatefulWidget {
  const AssistantRemovePreviewCard({
    super.key,
    required this.message,
    required this.payload,
  });

  final AssistantMessage message;
  final AiPendingRemovePayload payload;

  @override
  ConsumerState<AssistantRemovePreviewCard> createState() =>
      _AssistantRemovePreviewCardState();
}

class _AssistantRemovePreviewCardState
    extends ConsumerState<AssistantRemovePreviewCard> {
  late Set<String> _selectedIds;

  @override
  void initState() {
    super.initState();
    _selectedIds = widget.payload.matches.map((t) => t.id).toSet();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final controller = ref.read(assistantProvider.notifier);
    final status = widget.message.mutationStatus;

    if (status == AssistantMutationStatus.cancelled) {
      return _StatusNotice(
        icon: Icons.cancel_outlined,
        label: l10n.assistantCancelled,
        color: theme.colorScheme.onSurfaceVariant,
      );
    }

    if (status == AssistantMutationStatus.committed) {
      final count = widget.message.deletedTxns.length;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: <Widget>[
              Icon(Icons.delete_sweep_outlined, color: theme.colorScheme.error),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.assistantDeletedConfirmed(count),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  await controller.undoDeletedTransactions(widget.message.id);
                  if (context.mounted) {
                    showAppSnack(context, l10n.assistantRestored);
                  }
                },
                icon: const Icon(Icons.undo, size: 18),
                label: Text(l10n.assistantUndo),
              ),
            ],
          ),
        ),
      );
    }

    if (widget.payload.matches.isEmpty) {
      return _StatusNotice(
        icon: Icons.search_off,
        label: l10n.assistantNoMatches,
        color: theme.colorScheme.onSurfaceVariant,
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final txn in widget.payload.matches)
              Row(
                children: <Widget>[
                  Checkbox(
                    value: _selectedIds.contains(txn.id),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedIds.add(txn.id);
                        } else {
                          _selectedIds.remove(txn.id);
                        }
                      });
                    },
                  ),
                  Expanded(
                    child: TransactionTile(
                      txn: txn,
                      showSpace: true,
                      onTap: () => _pushTransaction(context, txn.id),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.error,
                      foregroundColor: theme.colorScheme.onError,
                    ),
                    onPressed: _selectedIds.isEmpty
                        ? null
                        : () async {
                            final deleted = await controller
                                .confirmPendingRemove(
                                  widget.message.id,
                                  _selectedIds.toList(growable: false),
                                );
                            if (deleted > 0 && context.mounted) {
                              showAppSnack(context, l10n.transactionDeleted);
                            }
                          },
                    icon: const Icon(Icons.delete_outline),
                    label: Text(l10n.assistantDeleteSelected),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () =>
                      controller.cancelPendingMutation(widget.message.id),
                  child: Text(l10n.cancel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AssistantAggregateCard extends StatelessWidget {
  const AssistantAggregateCard({super.key, required this.payload});

  final AiAggregatePayload payload;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = context.localeCode;
    final theme = Theme.of(context);
    final brightness = theme.brightness;

    final primaryMinor = switch (payload.metric) {
      AiAggregateMetric.net => payload.netMinor,
      AiAggregateMetric.average => payload.averageMinor,
      AiAggregateMetric.max => payload.maxMinor,
      AiAggregateMetric.min => payload.minMinor,
      _ => payload.totalMinor,
    };

    final maxBreakdown = payload.breakdown.fold<int>(
      0,
      (m, item) => item.amountMinor.abs() > m ? item.amountMinor.abs() : m,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                _MetaChip(label: payload.localizedPeriod(locale)),
                if (_periodBoundsLabel(
                      payload.periodStartDateKey,
                      payload.periodEndDateKey,
                      locale,
                    )
                    case final bounds when bounds.isNotEmpty)
                  _MetaChip(label: bounds),
                _MetaChip(label: payload.localizedSpace(locale)),
              ],
            ),
            const SizedBox(height: 12),
            if (payload.metric == AiAggregateMetric.count)
              Text(
                '${payload.count}',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              )
            else
              MoneyText(
                amountMinor: primaryMinor,
                currencyCode: payload.currencyCode,
                sign: payload.metric == AiAggregateMetric.net
                    ? MoneySign.auto
                    : MoneySign.none,
                color: theme.colorScheme.primary,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (payload.metric != AiAggregateMetric.balance) ...<Widget>[
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: <Widget>[
                  _MiniStat(
                    label: l10n.assistantCountLabel,
                    value: '${payload.count}',
                  ),
                  _MiniStat(
                    label: l10n.assistantAverageLabel,
                    value: formatMoney(
                      payload.averageMinor,
                      payload.currencyCode,
                      locale: locale == 'ar' ? 'ar_EG' : 'en_US',
                    ),
                  ),
                  _MiniStat(
                    label: l10n.assistantMaxLabel,
                    value: formatMoney(
                      payload.maxMinor,
                      payload.currencyCode,
                      locale: locale == 'ar' ? 'ar_EG' : 'en_US',
                    ),
                  ),
                ],
              ),
            ],
            if (payload.previousPeriodMinor != null) ...<Widget>[
              const SizedBox(height: 12),
              _PeriodComparison(
                currentLabel: payload.localizedPeriod(locale),
                currentMinor: payload.metric == AiAggregateMetric.count
                    ? payload.count
                    : primaryMinor,
                previousLabel: locale == 'ar'
                    ? (payload.previousPeriodLabelAr ??
                          l10n.assistantPreviousPeriod)
                    : (payload.previousPeriodLabelEn ??
                          l10n.assistantPreviousPeriod),
                previousMinor: payload.previousPeriodMinor!,
                isCount: payload.metric == AiAggregateMetric.count,
                currencyCode: payload.currencyCode,
                locale: locale,
              ),
            ],
            if (payload.spaceSummaries.isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              Text(l10n.assistantBySpace, style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              for (final summary in payload.spaceSummaries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _SpaceComparisonRow(
                    summary: summary,
                    currencyCode: payload.currencyCode,
                    locale: locale,
                  ),
                ),
            ],
            if (payload.breakdown.isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              Text(l10n.assistantBreakdown, style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              for (final item in payload.breakdown.take(6)) ...<Widget>[
                _BreakdownBarRow(
                  item: item,
                  maxAmount: maxBreakdown,
                  currencyCode: payload.currencyCode,
                  locale: locale,
                  fallbackColor: AppColors.incomeFor(brightness),
                ),
                const SizedBox(height: 10),
              ],
            ],
            if (payload.matchedTransactions.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  '${l10n.assistantMatchingTransactions} (${payload.matchedTransactions.length})',
                  style: theme.textTheme.labelLarge,
                ),
                children: <Widget>[
                  for (final txn in payload.matchedTransactions.take(8))
                    TransactionTile(
                      txn: txn,
                      showSpace: true,
                      onTap: () => _pushTransaction(context, txn.id),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class AssistantReportCard extends ConsumerStatefulWidget {
  const AssistantReportCard({super.key, required this.report});

  final AiFinancialReport report;

  @override
  ConsumerState<AssistantReportCard> createState() =>
      _AssistantReportCardState();
}

class _AssistantReportCardState extends ConsumerState<AssistantReportCard> {
  bool _exporting = false;

  Future<void> _shareTextSummary() async {
    if (_exporting) return;
    final l10n = context.l10n;
    final locale = context.localeCode;
    setState(() => _exporting = true);
    try {
      final text = FinancialQueryExecutor.formatReportText(
        widget.report,
        locale: locale,
      );
      try {
        await SharePlus.instance.share(
          ShareParams(
            text: text,
            subject:
                '${l10n.reports} · ${widget.report.localizedPeriod(locale)}',
          ),
        );
      } catch (_) {
        final docs = await getApplicationDocumentsDirectory();
        final file = File(
          p.join(
            docs.path,
            'fahim-afandi-report-${DateTime.now().millisecondsSinceEpoch}.md',
          ),
        );
        await file.writeAsString(text, flush: true);
        if (mounted) {
          showAppSnack(context, l10n.savedTo(file.path));
          return;
        }
      }
      if (mounted) {
        showAppSnack(context, l10n.assistantReportShared);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportCsv() async {
    if (_exporting) return;
    final l10n = context.l10n;
    setState(() => _exporting = true);
    try {
      final bytes = CsvService.buildTransactionsCsv(
        transactions: widget.report.transactions,
        accounts: ref.read(accountsRepositoryProvider).getAll(),
        categories: ref.read(categoriesRepositoryProvider).getAll(),
        spaces: ref.read(spacesRepositoryProvider).getAll(),
      );
      final fileName =
          'fahim-afandi-report-${DateTime.now().millisecondsSinceEpoch}.csv';
      final tempDir = await getTemporaryDirectory();
      final tempFile = File(p.join(tempDir.path, fileName));
      await tempFile.writeAsBytes(bytes, flush: true);
      try {
        await SharePlus.instance.share(
          ShareParams(
            files: <XFile>[XFile(tempFile.path, mimeType: 'text/csv')],
            fileNameOverrides: <String>[fileName],
            subject: l10n.exportCsv,
          ),
        );
        if (mounted) {
          showAppSnack(context, l10n.csvExported);
        }
      } catch (_) {
        final docs = await getApplicationDocumentsDirectory();
        final out = File(p.join(docs.path, fileName));
        await out.writeAsBytes(Uint8List.fromList(bytes), flush: true);
        if (mounted) {
          showAppSnack(context, l10n.savedTo(out.path));
        }
      }
    } catch (_) {
      if (mounted) {
        showAppSnack(context, l10n.csvExportFailed);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = context.localeCode;
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final report = widget.report;
    final netColor = report.netMinor >= 0
        ? AppColors.incomeFor(brightness)
        : AppColors.expenseFor(brightness);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.insights_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    report.localizedPeriod(locale),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: _MetaChip(label: report.localizedSpace(locale)),
                ),
              ],
            ),
            if (_periodBoundsLabel(
                  report.periodStartDateKey,
                  report.periodEndDateKey,
                  locale,
                )
                case final bounds when bounds.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, left: 32),
                child: Text(
                  bounds,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: _ReportMetric(
                      label: l10n.income,
                      amountMinor: report.incomeMinor,
                      currencyCode: report.currencyCode,
                      color: AppColors.incomeFor(brightness),
                    ),
                  ),
                  Expanded(
                    child: _ReportMetric(
                      label: l10n.expenses,
                      amountMinor: report.expenseMinor,
                      currencyCode: report.currencyCode,
                      color: AppColors.expenseFor(brightness),
                    ),
                  ),
                  Expanded(
                    child: _ReportMetric(
                      label: l10n.net,
                      amountMinor: report.netMinor,
                      currencyCode: report.currencyCode,
                      color: netColor,
                      sign: MoneySign.auto,
                    ),
                  ),
                ],
              ),
            ),
            if (report.savingsRate != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                '${l10n.assistantSavingsMargin}: ${report.savingsRate!.toStringAsFixed(1)}%',
                style: theme.textTheme.labelMedium?.copyWith(color: netColor),
              ),
            ],
            if (report.previousIncomeMinor != null ||
                report.previousExpenseMinor != null) ...<Widget>[
              const SizedBox(height: 8),
              _PreviousReportPeriod(report: report, locale: locale),
            ],
            if (report.periodBreakdown.isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                l10n.assistantPeriodBreakdown,
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              for (final bucket in report.periodBreakdown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _PeriodBreakdownRow(
                    bucket: bucket,
                    currencyCode: report.currencyCode,
                    locale: locale,
                  ),
                ),
            ],
            if (report.spaceSummaries.length > 1) ...<Widget>[
              const SizedBox(height: 14),
              Text(l10n.assistantBySpace, style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              for (final summary in report.spaceSummaries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _SpaceComparisonRow(
                    summary: summary,
                    currencyCode: report.currencyCode,
                    locale: locale,
                  ),
                ),
            ],
            if (report.topExpenseCategories.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(l10n.spendingByCategory, style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              for (final cat in report.topExpenseCategories.take(5))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _BreakdownBarRow(
                    item: AiBreakdownItem(
                      id: cat.categoryId,
                      labelEn: cat.category?.nameEn ?? 'Uncategorized',
                      labelAr: cat.category?.nameAr ?? 'بدون فئة',
                      amountMinor: cat.amountMinor,
                      count: 1,
                      colorValue: cat.category?.color,
                      iconKey: cat.category?.iconKey,
                    ),
                    maxAmount: report.topExpenseCategories.first.amountMinor,
                    currencyCode: report.currencyCode,
                    locale: locale,
                    fallbackColor: AppColors.gold,
                  ),
                ),
            ],
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final exportButton = OutlinedButton.icon(
                  onPressed: _exporting ? null : _exportCsv,
                  icon: const Icon(Icons.table_chart_outlined, size: 18),
                  label: Text(
                    l10n.exportCsv,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
                final shareButton = FilledButton.tonalIcon(
                  onPressed: _exporting ? null : _shareTextSummary,
                  icon: const Icon(Icons.ios_share_outlined, size: 18),
                  label: Text(
                    l10n.assistantShareReport,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
                if (constraints.maxWidth < 360) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      exportButton,
                      const SizedBox(height: 8),
                      shareButton,
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    Expanded(child: exportButton),
                    const SizedBox(width: 8),
                    Expanded(child: shareButton),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

String _periodBoundsLabel(String? start, String? end, String locale) {
  if (start == null && end == null) {
    return '';
  }
  if (start != null && end != null) {
    if (start == end) {
      return formatDateKey(start, locale);
    }
    return '${formatDateKey(start, locale)} – ${formatDateKey(end, locale)}';
  }
  if (start != null) {
    return '${formatDateKey(start, locale)} →';
  }
  return '→ ${formatDateKey(end!, locale)}';
}

class _PeriodBreakdownRow extends StatelessWidget {
  const _PeriodBreakdownRow({
    required this.bucket,
    required this.currencyCode,
    required this.locale,
  });

  final AiPeriodBreakdown bucket;
  final String currencyCode;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final moneyLocale = locale == 'ar' ? 'ar_EG' : 'en_US';
    final net = bucket.netMinor;
    final netColor = net >= 0
        ? AppColors.incomeFor(theme.brightness)
        : AppColors.expenseFor(theme.brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  bucket.localizedLabel(locale),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${bucket.count}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: <Widget>[
              Text(
                '${l10n.income}: ${formatMoney(bucket.incomeMinor, currencyCode, locale: moneyLocale)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.incomeFor(theme.brightness),
                ),
              ),
              Text(
                '${l10n.expenses}: ${formatMoney(bucket.expenseMinor, currencyCode, locale: moneyLocale)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.expenseFor(theme.brightness),
                ),
              ),
              Text(
                '${l10n.net}: ${formatMoney(net, currencyCode, locale: moneyLocale)}',
                style: theme.textTheme.labelSmall?.copyWith(color: netColor),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PeriodComparison extends StatelessWidget {
  const _PeriodComparison({
    required this.currentLabel,
    required this.currentMinor,
    required this.previousLabel,
    required this.previousMinor,
    required this.isCount,
    required this.currencyCode,
    required this.locale,
  });

  final String currentLabel;
  final int currentMinor;
  final String previousLabel;
  final int previousMinor;
  final bool isCount;
  final String currencyCode;
  final String locale;

  String _format(int value, {bool signed = false}) {
    if (isCount) {
      final sign = signed && value > 0 ? '+' : '';
      return '$sign$value';
    }
    final moneyLocale = locale == 'ar' ? 'ar_EG' : 'en_US';
    if (signed) {
      final sign = value > 0 ? '+' : '';
      return '$sign${formatMoney(value, currencyCode, locale: moneyLocale)}';
    }
    return formatMoney(value, currencyCode, locale: moneyLocale);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final delta = currentMinor - previousMinor;
    final deltaColor = delta >= 0
        ? AppColors.incomeFor(theme.brightness)
        : AppColors.expenseFor(theme.brightness);
    final percent = previousMinor == 0 ? null : ((delta / previousMinor) * 100);
    final percentText = percent == null
        ? ''
        : ' (${percent >= 0 ? '+' : ''}${percent.toStringAsFixed(1)}%)';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.compare_arrows,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.assistantPeriodComparison,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 340 ? 3 : 2;
              final spacing = 12.0;
              final itemWidth =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: 8,
                children: <Widget>[
                  SizedBox(
                    width: itemWidth,
                    child: _ComparisonValue(
                      label: currentLabel,
                      value: _format(currentMinor),
                    ),
                  ),
                  SizedBox(
                    width: itemWidth,
                    child: _ComparisonValue(
                      label: previousLabel,
                      value: _format(previousMinor),
                    ),
                  ),
                  SizedBox(
                    width: itemWidth,
                    child: _ComparisonValue(
                      label: l10n.assistantChange,
                      value: '${_format(delta, signed: true)}$percentText',
                      color: deltaColor,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ComparisonValue extends StatelessWidget {
  const _ComparisonValue({
    required this.label,
    required this.value,
    this.color,
  });

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            value,
            maxLines: 1,
            style: theme.textTheme.labelLarge?.copyWith(
              color: color ?? theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _PreviousReportPeriod extends StatelessWidget {
  const _PreviousReportPeriod({required this.report, required this.locale});

  final AiFinancialReport report;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final prevIncome = report.previousIncomeMinor ?? 0;
    final prevExpense = report.previousExpenseMinor ?? 0;
    final prevNet = prevIncome - prevExpense;
    final moneyLocale = locale == 'ar' ? 'ar_EG' : 'en_US';
    final previousLabel = report.localizedPreviousPeriod(locale);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            previousLabel == null
                ? l10n.assistantPreviousPeriod
                : '${l10n.assistantPreviousPeriod} · $previousLabel',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: <Widget>[
              Text(
                '${l10n.income}: ${formatMoney(prevIncome, report.currencyCode, locale: moneyLocale)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.incomeFor(theme.brightness),
                ),
              ),
              Text(
                '${l10n.expenses}: ${formatMoney(prevExpense, report.currencyCode, locale: moneyLocale)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.expenseFor(theme.brightness),
                ),
              ),
              Text(
                '${l10n.net}: ${formatMoney(prevNet, report.currencyCode, locale: moneyLocale)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class AssistantHelpCard extends StatelessWidget {
  const AssistantHelpCard({
    super.key,
    required this.payload,
    required this.onPickExample,
  });

  final AiHelpPayload payload;
  final ValueChanged<String> onPickExample;

  @override
  Widget build(BuildContext context) {
    final locale = context.localeCode;
    final examples = locale == 'ar' ? payload.examplesAr : payload.examplesEn;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final example in examples)
          ActionChip(
            label: Text(example),
            onPressed: () => onPickExample(example),
          ),
      ],
    );
  }
}

class _StatusNotice extends StatelessWidget {
  const _StatusNotice({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      '$label: $value',
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _ReportMetric extends StatelessWidget {
  const _ReportMetric({
    required this.label,
    required this.amountMinor,
    required this.currencyCode,
    required this.color,
    this.sign = MoneySign.none,
  });

  final String label;
  final int amountMinor;
  final String currencyCode;
  final Color color;
  final MoneySign sign;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: MoneyText(
            amountMinor: amountMinor,
            currencyCode: currencyCode,
            sign: sign,
            color: color,
            style: theme.textTheme.titleSmall,
          ),
        ),
      ],
    );
  }
}

class _SpaceComparisonRow extends StatelessWidget {
  const _SpaceComparisonRow({
    required this.summary,
    required this.currencyCode,
    required this.locale,
  });

  final AiSpaceSummary summary;
  final String currencyCode;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                summary.space.kind == SpaceKind.business
                    ? Icons.storefront_outlined
                    : Icons.person_outline,
                size: 18,
                color: Color(summary.space.color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  summary.space.localizedName(locale),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              MoneyText(
                amountMinor: summary.incomeMinor,
                currencyCode: currencyCode,
                sign: MoneySign.positive,
                color: AppColors.incomeFor(brightness),
                style: theme.textTheme.labelMedium,
              ),
              MoneyText(
                amountMinor: summary.expenseMinor,
                currencyCode: currencyCode,
                sign: MoneySign.negative,
                color: AppColors.expenseFor(brightness),
                style: theme.textTheme.labelMedium,
              ),
              Text(
                '${l10n.net}: ${formatMoney(summary.netMinor, currencyCode, locale: locale == 'ar' ? 'ar_EG' : 'en_US')}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BreakdownBarRow extends StatelessWidget {
  const _BreakdownBarRow({
    required this.item,
    required this.maxAmount,
    required this.currencyCode,
    required this.locale,
    required this.fallbackColor,
  });

  final AiBreakdownItem item;
  final int maxAmount;
  final String currencyCode;
  final String locale;
  final Color fallbackColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = item.colorValue != null
        ? Color(item.colorValue!)
        : fallbackColor;
    final ratio = maxAmount <= 0 ? 0.0 : item.amountMinor.abs() / maxAmount;
    return Row(
      children: <Widget>[
        if (item.iconKey != null) ...<Widget>[
          CategoryAvatar(
            iconKey: item.iconKey!,
            colorValue: color.toARGB32(),
            size: 30,
          ),
          const SizedBox(width: 10),
        ] else ...<Widget>[
          Icon(AppIcons.forKey('chart'), size: 18, color: color),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              LayoutBuilder(
                builder: (context, constraints) {
                  return Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          item.localizedLabel(locale),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth * 0.52,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: MoneyText(
                            amountMinor: item.amountMinor,
                            currencyCode: currencyCode,
                            style: theme.textTheme.labelMedium,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0.0, 1.0).toDouble(),
                  minHeight: 5,
                  color: color,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
