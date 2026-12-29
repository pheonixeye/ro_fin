import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/llm/resource_sampler.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/l10n.dart';
import 'assistant_controller.dart';

/// Live CPU/RAM/GPU usage strip shown while using the assistant.
///
/// CPU is process-wide (100% equals one saturated core); RAM is process RSS.
/// GPU offload is reported truthfully: this app keeps llama.cpp inference on
/// the CPU (0 GPU layers), so the UI shows "CPU only" instead of inventing a
/// vendor-specific GPU percentage.
class AssistantResourceMonitor extends ConsumerStatefulWidget {
  const AssistantResourceMonitor({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<AssistantResourceMonitor> createState() =>
      _AssistantResourceMonitorState();
}

class _AssistantResourceMonitorState
    extends ConsumerState<AssistantResourceMonitor> {
  final AiResourceSampler _sampler = AiResourceSampler();
  Timer? _timer;
  AiResourceSnapshot? _snapshot;
  bool _expanded = false;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _sample());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _sample() {
    if (!mounted) {
      return;
    }
    final metrics = ref.read(llmDiagnosticsProvider);
    final snapshot = _sampler.sample(gpuLayers: metrics?.gpuLayers ?? 0);
    if (mounted) {
      setState(() => _snapshot = snapshot);
    }
  }

  void _setPolling(bool enabled) {
    if (enabled == _polling) {
      return;
    }
    _polling = enabled;
    if (enabled) {
      _timer = Timer.periodic(
        const Duration(milliseconds: 900),
        (_) => _sample(),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => _sample());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final state = ref.watch(assistantProvider);
    final metrics = ref.watch(llmDiagnosticsProvider);
    final active =
        state.isListening || state.isTranscribing || state.processingCommand;
    _setPolling(active || _expanded);

    final snapshot = _snapshot;
    final gpuLayers = metrics?.gpuLayers ?? snapshot?.gpuLayers ?? 0;
    final gpuLabel = gpuLayers == 0
        ? l10n.assistantResourcesGpuCpuOnly
        : l10n.assistantResourcesGpuLayers('$gpuLayers');
    final cpuLabel = snapshot?.cpuPercent == null
        ? '—'
        : '${snapshot!.cpuPercent!.round()}%';
    final ramLabel = _formatBytes(snapshot?.rssBytes);
    final compact = widget.compact;

    return Container(
      padding: EdgeInsets.fromLTRB(12, compact ? 6 : 8, 8, compact ? 7 : 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: active
              ? theme.colorScheme.primary.withValues(alpha: 0.55)
              : theme.colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                active ? Icons.memory : Icons.memory_outlined,
                size: 18,
                color: active
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.assistantResourcesTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      (compact
                              ? theme.textTheme.labelMedium
                              : theme.textTheme.labelLarge)
                          ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: active
                      ? theme.colorScheme.primaryContainer
                      : theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: active
                            ? AppColors.incomeFor(theme.brightness)
                            : theme.colorScheme.onSurfaceVariant,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      active
                          ? l10n.assistantResourcesActive
                          : l10n.assistantResourcesIdle,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: active
                            ? theme.colorScheme.onPrimaryContainer
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (!compact)
                IconButton(
                  key: const ValueKey('assistant-resources-toggle'),
                  tooltip: _expanded
                      ? l10n.close
                      : l10n.assistantResourcesTitle,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  onPressed: () {
                    setState(() => _expanded = !_expanded);
                    if (_expanded || active) {
                      _sample();
                    }
                  },
                  icon: Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              _ResourceChip(
                icon: Icons.speed_outlined,
                label: l10n.assistantResourcesCpu,
                value: cpuLabel,
                compact: compact,
              ),
              _ResourceChip(
                icon: Icons.storage_outlined,
                label: l10n.assistantResourcesRam,
                value: ramLabel,
                compact: compact,
              ),
              _ResourceChip(
                icon: Icons.developer_board_outlined,
                label: l10n.assistantResourcesGpu,
                value: gpuLabel,
                compact: compact,
              ),
            ],
          ),
          if (_expanded && !compact) ...<Widget>[
            const SizedBox(height: 8),
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            const SizedBox(height: 6),
            Text(
              '${l10n.assistantResourcesPeak}: ${_formatBytes(snapshot?.maxRssBytes)}'
              '   ·   ${l10n.assistantResourcesSystem}: '
              '${_formatSystemMemory(snapshot, l10n.assistantResourcesAvailable)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (metrics != null) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                metrics.error != null
                    ? l10n.assistantLlmLastError(metrics.error!)
                    : l10n.assistantResourcesLlmLast(
                        metrics.tokensPerSecond != null
                            ? metrics.tokensPerSecond!.toStringAsFixed(1)
                            : '—',
                        metrics.maxRssBytes != null
                            ? (metrics.maxRssBytes! / (1024 * 1024))
                                  .toStringAsFixed(0)
                            : '—',
                      ),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  String _formatBytes(int? bytes) {
    if (bytes == null || bytes <= 0) {
      return '—';
    }
    final mb = bytes / (1024 * 1024);
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(1)} GB';
    }
    return '${mb.toStringAsFixed(0)} MB';
  }

  String _formatSystemMemory(AiResourceSnapshot? snapshot, String available) {
    final avail = snapshot?.availableMemoryBytes;
    final total = snapshot?.totalMemoryBytes;
    if (avail == null || total == null || total <= 0) {
      return '—';
    }
    return '${_formatBytes(avail)} $available / ${_formatBytes(total)}';
  }
}

class _ResourceChip extends StatelessWidget {
  const _ResourceChip({
    required this.icon,
    required this.label,
    required this.value,
    required this.compact,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 8,
        vertical: compact ? 4 : 5,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: compact ? 12 : 13, color: muted),
          const SizedBox(width: 4),
          Text(
            '$label ',
            style: theme.textTheme.labelSmall?.copyWith(color: muted),
          ),
          Text(
            value,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
