import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ai_models.dart';
import '../../core/ai/offline_voice_service.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/common.dart';
import 'assistant_cards.dart';
import 'assistant_controller.dart';
import 'assistant_resource_monitor.dart';
import 'assistant_settings_sheet.dart';

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _submitText([String? overrideText]) async {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty) {
      return;
    }
    if (overrideText == null) {
      _inputController.clear();
    }
    await ref.read(assistantProvider.notifier).submitCommand(text);
    _scrollToBottom();
  }

  void _handleError(AssistantErrorEvent error) {
    final l10n = context.l10n;
    switch (error.code) {
      case VoiceSttErrorCode.modelNotConfigured:
        showAppSnack(context, l10n.assistantVoiceSetupHint);
        showAssistantSettingsSheet(context);
      case VoiceSttErrorCode.permissionDenied:
        showAppSnack(context, l10n.assistantMicPermissionDenied);
      case VoiceSttErrorCode.recordingTooShort:
        showAppSnack(context, l10n.assistantRecordingTooShort);
      case VoiceSttErrorCode.modelLoadFailed:
      case VoiceSttErrorCode.transcriptionFailed:
        if (error.details == 'empty') {
          showAppSnack(context, l10n.assistantNoSpeechDetected);
        } else {
          showAppSnack(
            context,
            l10n.assistantSttError(error.details ?? l10n.unknown),
          );
        }
    }
    ref.read(assistantProvider.notifier).clearError();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = context.localeCode;
    final theme = Theme.of(context);
    final state = ref.watch(assistantProvider);
    final config = ref.watch(assistantConfigProvider);
    final llmAvailability = ref.watch(localLlmAvailabilityProvider);
    final activeSpaceId = ref.watch(activeSpaceIdProvider);
    final spaces = ref.watch(sortedSpacesProvider);

    ref.listen<AssistantState>(assistantProvider, (previous, next) {
      if (next.lastError != null && next.lastError != previous?.lastError) {
        _handleError(next.lastError!);
      }
      if (next.messages.length != previous?.messages.length) {
        _scrollToBottom();
      }
    });

    final spaceName = activeSpaceId == 'all'
        ? l10n.allSpaces
        : spaces
                  .where((s) => s.id == activeSpaceId)
                  .firstOrNull
                  ?.localizedName(locale) ??
              l10n.allSpaces;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: <Widget>[
            Flexible(
              child: Text(l10n.assistantTitle, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.shield_outlined,
                    size: 12,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    l10n.assistantOfflineBadge,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: <Widget>[
          if (state.messages.isNotEmpty)
            IconButton(
              tooltip: l10n.assistantClearChat,
              onPressed: () =>
                  ref.read(assistantProvider.notifier).clearConversation(),
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
          IconButton(
            tooltip: l10n.assistantSettingsTitle,
            onPressed: () => showAssistantSettingsSheet(context),
            icon: const Icon(Icons.tune_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (config.engineMode == AiEngineMode.hybridLocalLlm &&
              llmAvailability != LocalLlmAvailability.ready)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Material(
                color: theme.colorScheme.errorContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: () => showAssistantSettingsSheet(context),
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                l10n.assistantLlmFallbackNlu,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                assistantLlmAvailabilityLabel(
                                  l10n,
                                  llmAvailability,
                                ),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer
                                      .withValues(alpha: 0.8),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (!config.hasConfiguredSttFiles)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Material(
                color: theme.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  onTap: () => showAssistantSettingsSheet(context),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.mic_none_outlined,
                          color: theme.colorScheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                l10n.assistantVoiceSetupHint,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                l10n.assistantSetupVoice,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: state.messages.isEmpty
                ? _EmptyAssistantView(
                    spaceLabel: spaceName,
                    voiceReady: config.hasConfiguredSttFiles,
                    onPickExample: (cmd) => _submitText(cmd),
                    onSetupVoice: () => showAssistantSettingsSheet(context),
                  )
                : ListView.separated(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: state.messages.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final msg = state.messages[index];
                      return AssistantMessageBubble(
                        message: msg,
                        onPickExample: (cmd) => _submitText(cmd),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: const AssistantResourceMonitor(),
          ),
          _InputDock(
            controller: _inputController,
            state: state,
            voiceReady: config.hasConfiguredSttFiles,
            onSend: () => _submitText(),
            onToggleVoice: () =>
                ref.read(assistantProvider.notifier).toggleVoiceCapture(),
            onCancelVoice: () =>
                ref.read(assistantProvider.notifier).cancelVoiceCapture(),
          ),
        ],
      ),
    );
  }
}

class _EmptyAssistantView extends StatelessWidget {
  const _EmptyAssistantView({
    required this.spaceLabel,
    required this.voiceReady,
    required this.onPickExample,
    required this.onSetupVoice,
  });

  final String spaceLabel;
  final bool voiceReady;
  final ValueChanged<String> onPickExample;
  final VoidCallback onSetupVoice;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = context.localeCode;
    final theme = Theme.of(context);
    final isAr = locale == 'ar';

    final examples = isAr
        ? const <String>[
            'صرفت 120 على غداء من الكاش شخصي',
            'استلمت 8500 مبيعات في البنك للشغل',
            'حولت 1500 من البنك إلى الكاش',
            'احذف آخر معاملة',
            'صرفت كام في العمل هذا الشهر؟',
            'قارن بين الشخصي والعمل هذا الشهر',
            'اعمل تقرير هذا الشهر',
            'رصيد حساباتي كام؟',
          ]
        : const <String>[
            'Spent 120 on lunch from cash personal',
            'Received 8500 business sales to bank',
            'Transfer 1500 from bank to cash',
            'Delete my last expense',
            'How much did I spend on business this month?',
            'Compare personal vs business this month',
            'Generate report for this month',
            'What are my account balances?',
          ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[AppColors.tealDeep, AppColors.teal],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.auto_awesome_outlined,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.assistantTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${l10n.space}: $spaceLabel · ${voiceReady ? l10n.assistantVoiceReady : l10n.assistantVoiceNotSet}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                l10n.assistantSubtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.88),
                  height: 1.5,
                ),
              ),
              if (!voiceReady) ...<Widget>[
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: onSetupVoice,
                  icon: const Icon(Icons.mic_outlined, size: 18),
                  label: Text(l10n.assistantSetupVoice),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text(l10n.assistantExamplesTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final example in examples)
              ActionChip(
                avatar: const Icon(Icons.bolt_outlined, size: 16),
                label: Text(example),
                onPressed: () => onPickExample(example),
              ),
          ],
        ),
      ],
    );
  }
}

class AssistantMessageBubble extends StatelessWidget {
  const AssistantMessageBubble({
    super.key,
    required this.message,
    required this.onPickExample,
    this.inQuickPanel = false,
  });

  final AssistantMessage message;
  final ValueChanged<String> onPickExample;
  final bool inQuickPanel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    if (message.isUser) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(
            message.text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onPrimary,
            ),
          ),
        ),
      );
    }

    final payload = message.result?.payload;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 340),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(message.text, style: theme.textTheme.bodyMedium),
          ),
        ),
        if (message.result != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  message.result!.command.engineSource == 'local_llm'
                      ? Icons.auto_awesome
                      : Icons.memory,
                  size: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  message.result!.command.engineSource == 'local_llm'
                      ? l10n.assistantEngineLocalLlm
                      : l10n.assistantEngineBuiltInNlu,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        if (payload != null) ...<Widget>[
          const SizedBox(height: 8),
          switch (payload) {
            AiPendingAddPayload() => AssistantAddPreviewCard(
              message: message,
              showEditForm: !inQuickPanel,
            ),
            AiPendingRemovePayload() => AssistantRemovePreviewCard(
              message: message,
              payload: payload,
            ),
            AiAggregatePayload() => AssistantAggregateCard(payload: payload),
            AiReportPayload() => AssistantReportCard(report: payload.report),
            AiHelpPayload() => AssistantHelpCard(
              payload: payload,
              onPickExample: onPickExample,
            ),
          },
        ],
      ],
    );
  }
}

class _InputDock extends StatelessWidget {
  const _InputDock({
    required this.controller,
    required this.state,
    required this.voiceReady,
    required this.onSend,
    required this.onToggleVoice,
    required this.onCancelVoice,
  });

  final TextEditingController controller;
  final AssistantState state;
  final bool voiceReady;
  final VoidCallback onSend;
  final VoidCallback onToggleVoice;
  final VoidCallback onCancelVoice;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        top: false,
        child: state.isListening
            ? Row(
                children: <Widget>[
                  IconButton(
                    tooltip: l10n.cancel,
                    onPressed: onCancelVoice,
                    icon: const Icon(Icons.close),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          l10n.assistantListening,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: state.amplitude.clamp(0.08, 1.0),
                            minHeight: 6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                    ),
                    onPressed: onToggleVoice,
                    icon: const Icon(Icons.stop),
                    label: Text(l10n.assistantMicStop),
                  ),
                ],
              )
            : state.isTranscribing
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    l10n.assistantTranscribing,
                    style: theme.textTheme.labelLarge,
                  ),
                ],
              )
            : Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => onSend(),
                      decoration: InputDecoration(
                        hintText: l10n.assistantInputHint,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: l10n.assistantMicStart,
                    onPressed: onToggleVoice,
                    icon: Icon(
                      voiceReady ? Icons.mic : Icons.mic_none_outlined,
                      color: voiceReady
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    tooltip: l10n.assistantSend,
                    onPressed: state.processingCommand ? null : onSend,
                    icon: state.processingCommand
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
      ),
    );
  }
}
