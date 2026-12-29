import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide LockState;

import '../../core/ai/offline_voice_service.dart';
import '../../core/utils/l10n.dart';
import '../../l10n/generated/app_localizations.dart';
import 'assistant_controller.dart';
import 'assistant_resource_monitor.dart';
import 'assistant_screen.dart';
import 'quick_assistant_controller.dart';

/// Compact assistant panel shown over the current app when the user taps the
/// floating Android bubble.
///
/// It reuses the main engine's assistant controller, encrypted database and
/// STT backend. Writes still go through the normal preview + confirm card.
class QuickAssistantOverlay extends ConsumerStatefulWidget {
  const QuickAssistantOverlay({
    super.key,
    required this.startMessageIndex,
    required this.onDismiss,
  });

  final int startMessageIndex;
  final Future<void> Function() onDismiss;

  @override
  ConsumerState<QuickAssistantOverlay> createState() =>
      _QuickAssistantOverlayState();
}

class _QuickAssistantOverlayState extends ConsumerState<QuickAssistantOverlay> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startVoice());
  }

  Future<void> _startVoice() async {
    if (!mounted) {
      return;
    }
    final config = ref.read(assistantConfigProvider);
    if (!config.hasConfiguredSttFiles) {
      return;
    }
    if (ref.read(assistantProvider).voicePhase != AssistantVoicePhase.idle) {
      return;
    }
    await ref.read(assistantProvider.notifier).startVoiceCapture();
  }

  String _sttErrorText(AppLocalizations l10n, AssistantErrorEvent error) {
    return switch (error.code) {
      VoiceSttErrorCode.modelNotConfigured => l10n.assistantVoiceSetupHint,
      VoiceSttErrorCode.permissionDenied => l10n.assistantMicPermissionDenied,
      VoiceSttErrorCode.recordingTooShort => l10n.assistantRecordingTooShort,
      VoiceSttErrorCode.modelLoadFailed ||
      VoiceSttErrorCode.transcriptionFailed =>
        error.details == 'empty'
            ? l10n.assistantNoSpeechDetected
            : l10n.assistantSttError(error.details ?? l10n.unknown),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final state = ref.watch(assistantProvider);
    final config = ref.watch(assistantConfigProvider);

    final allMessages = state.messages;
    final start = widget.startMessageIndex.clamp(0, allMessages.length);
    final quickMessages = allMessages.sublist(start);
    final hasModel = config.hasConfiguredSttFiles;

    return QuickAssistantScope(
      child: Material(
        color: Colors.transparent,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            GestureDetector(
              key: const ValueKey('quick-assistant-scrim'),
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onDismiss(),
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.48)),
            ),
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 440,
                      maxHeight: MediaQuery.sizeOf(context).height * 0.82,
                    ),
                    child: Material(
                      key: const ValueKey('quick-assistant-panel'),
                      color: theme.colorScheme.surface,
                      elevation: 16,
                      borderRadius: BorderRadius.circular(28),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              16,
                              12,
                              8,
                              12,
                            ),
                            child: Row(
                              children: <Widget>[
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primaryContainer,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.mic_none_rounded,
                                    size: 20,
                                    color: theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        l10n.quickAssistantTitle,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      Text(
                                        l10n.assistantOfflineBadge,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  key: const ValueKey('quick-assistant-close'),
                                  tooltip: l10n.close,
                                  onPressed: () => widget.onDismiss(),
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          Flexible(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  _buildStatusCard(
                                    context,
                                    l10n,
                                    theme,
                                    state: state,
                                    hasModel: hasModel,
                                    hasMessages: quickMessages.isNotEmpty,
                                  ),
                                  const SizedBox(height: 10),
                                  const AssistantResourceMonitor(compact: true),
                                  if (state.lastError != null) ...<Widget>[
                                    const SizedBox(height: 10),
                                    _QuickNotice(
                                      icon: Icons.error_outline,
                                      text: _sttErrorText(
                                        l10n,
                                        state.lastError!,
                                      ),
                                      color: theme.colorScheme.error,
                                    ),
                                  ],
                                  if (quickMessages.isNotEmpty) ...<Widget>[
                                    const SizedBox(height: 12),
                                    for (final message
                                        in quickMessages) ...<Widget>[
                                      AssistantMessageBubble(
                                        message: message,
                                        inQuickPanel: true,
                                        onPickExample: (command) => ref
                                            .read(assistantProvider.notifier)
                                            .submitCommand(command),
                                      ),
                                      const SizedBox(height: 10),
                                    ],
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const Divider(height: 1),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                8,
                                4,
                                8,
                                4,
                              ),
                              child: TextButton(
                                key: const ValueKey('quick-assistant-done'),
                                onPressed: () => widget.onDismiss(),
                                child: Text(l10n.done),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusCard(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme, {
    required AssistantState state,
    required bool hasModel,
    required bool hasMessages,
  }) {
    if (!hasModel) {
      return _QuickNotice(
        icon: Icons.mic_off_outlined,
        text: l10n.quickAssistantNeedModel,
        color: theme.colorScheme.onSurfaceVariant,
      );
    }

    if (state.isListening) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.colorScheme.primary),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.graphic_eq, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.quickAssistantListeningHint,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: state.amplitude.clamp(0.08, 1.0),
                minHeight: 8,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('quick-assistant-stop'),
                    onPressed: () => ref
                        .read(assistantProvider.notifier)
                        .stopAndProcessVoice(),
                    icon: const Icon(Icons.stop),
                    label: Text(l10n.assistantMicStop),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: () =>
                      ref.read(assistantProvider.notifier).cancelVoiceCapture(),
                  child: Text(l10n.cancel),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (state.isTranscribing) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Row(
          children: <Widget>[
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(l10n.assistantTranscribing),
          ],
        ),
      );
    }

    return FilledButton.icon(
      key: const ValueKey('quick-assistant-start'),
      onPressed: _startVoice,
      icon: const Icon(Icons.mic),
      label: Text(
        hasMessages ? l10n.quickAssistantSpeakAgain : l10n.assistantMicStart,
      ),
    );
  }
}

class _QuickNotice extends StatelessWidget {
  const _QuickNotice({
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
