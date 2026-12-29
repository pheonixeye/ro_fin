import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/ai/ai_models.dart';
import '../../core/ai/assistant_settings.dart';
import '../../core/ai/local_model_manager.dart';
import '../../core/ai/model_catalog.dart';
import '../../core/services/external_link_service.dart';
import '../../core/services/floating_assistant_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/common.dart';
import '../../l10n/generated/app_localizations.dart';
import 'assistant_controller.dart';

String assistantLlmAvailabilityLabel(
  AppLocalizations l10n,
  LocalLlmAvailability status,
) {
  return switch (status) {
    LocalLlmAvailability.ready => l10n.assistantLlmStatusReady,
    LocalLlmAvailability.disabledByBuild =>
      l10n.assistantLlmStatusDisabledByBuild,
    LocalLlmAvailability.unsupportedDevice =>
      l10n.assistantLlmStatusUnsupported,
    LocalLlmAvailability.missingModel => l10n.assistantLlmStatusMissing,
    LocalLlmAvailability.invalidModel => l10n.assistantLlmStatusInvalidModel,
    LocalLlmAvailability.lowMemory => l10n.assistantLlmStatusLowMemory,
    LocalLlmAvailability.insufficientStorage => l10n.assistantLlmStatusStorage,
    LocalLlmAvailability.noModel => l10n.assistantLlmNotAttached,
  };
}

Future<void> showAssistantSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _AssistantSettingsSheet(),
  );
}

class _AssistantSettingsSheet extends ConsumerStatefulWidget {
  const _AssistantSettingsSheet();

  @override
  ConsumerState<_AssistantSettingsSheet> createState() =>
      _AssistantSettingsSheetState();
}

class _AssistantSettingsSheetState
    extends ConsumerState<_AssistantSettingsSheet> {
  bool _busy = false;
  bool _floatingBusy = false;

  Future<void> _pickAndImportSttFiles() async {
    if (_busy) return;
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: l10n.assistantSttSection,
        type: FileType.any,
      );
      if (picked.isEmpty || !mounted) {
        return;
      }

      final paths = picked
          .map((f) => f.path)
          .whereType<String>()
          .where((path) => path.isNotEmpty)
          .toList(growable: false);

      final detected = LocalModelManager.detectSttFiles(paths);
      if (!detected.isValid) {
        showAppSnack(context, l10n.assistantModelImportFailed);
        return;
      }

      final notifier = ref.read(assistantConfigProvider.notifier);
      if (detected.modelType == OfflineSttModelType.whisper) {
        await notifier.importWhisperFiles(
          encoderPath: detected.encoderPath,
          decoderPath: detected.decoderPath,
          tokensPath: detected.tokensPath,
        );
      } else if (detected.modelType == OfflineSttModelType.tinyAsr) {
        await notifier.importTinyAsrFile(detected.singleModelPath);
      } else {
        await notifier.importSingleModelFiles(
          modelType: detected.modelType!,
          modelPath: detected.singleModelPath,
          tokensPath: detected.tokensPath,
        );
      }

      if (mounted) {
        showAppSnack(context, l10n.assistantModelImported);
      }
    } catch (_) {
      if (mounted) {
        showAppSnack(context, l10n.assistantModelImportFailed);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _pickLocalDirectoryDesktop() async {
    if (_busy) return;
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      final dirUri = await FilePicker.pickDirectory(
        dialogTitle: l10n.assistantImportFolder,
      );
      if (dirUri == null || !mounted) {
        return;
      }
      if (!dirUri.isScheme('file')) {
        showAppSnack(context, l10n.assistantModelImportFailed);
        return;
      }
      final ok = await ref
          .read(assistantConfigProvider.notifier)
          .importSttDirectory(dirUri.toFilePath());
      if (mounted) {
        showAppSnack(
          context,
          ok ? l10n.assistantModelImported : l10n.assistantModelImportFailed,
        );
      }
    } catch (_) {
      if (mounted) {
        showAppSnack(context, l10n.assistantModelImportFailed);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openModelPage(ModelCatalogEntry entry) async {
    final uri = Uri.tryParse(entry.downloadUrl);
    var opened = false;
    if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
      try {
        opened = await ref.read(externalLinkOpenerProvider)(uri);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened && mounted) {
      showAppSnack(context, context.l10n.assistantModelOpenFailed);
    }
  }

  Future<void> _pickLlmFile() async {
    if (_busy) return;
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: l10n.assistantPickLlmFile,
        type: FileType.any,
      );
      final path = picked?.path;
      if (path == null || path.isEmpty || !mounted) {
        return;
      }
      await ref.read(assistantConfigProvider.notifier).importLocalLlmFile(path);
      if (mounted) {
        ref.read(llmDiagnosticsProvider.notifier).clear();
        showAppSnack(context, l10n.assistantLlmAttached);
      }
    } catch (_) {
      if (mounted) {
        showAppSnack(context, l10n.assistantLlmInvalidFile);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _toggleFloatingAssistant(bool value) async {
    if (_floatingBusy) {
      return;
    }
    final l10n = context.l10n;
    final platform = ref.read(floatingAssistantPlatformProvider);
    final notifier = ref.read(assistantConfigProvider.notifier);
    setState(() => _floatingBusy = true);
    try {
      if (value) {
        if (!ref.read(assistantConfigProvider).hasConfiguredSttFiles) {
          if (mounted) {
            showAppSnack(context, l10n.floatingAssistantNeedModel);
          }
          return;
        }
        var granted = await platform.isOverlayPermissionGranted();
        if (!granted) {
          granted = await platform.requestOverlayPermission();
        }
        if (!mounted) {
          return;
        }
        if (!granted) {
          showAppSnack(context, l10n.floatingAssistantPermissionDenied);
          return;
        }
        final started = await platform.startBubble();
        if (!mounted) {
          return;
        }
        if (!started) {
          showAppSnack(context, l10n.floatingAssistantEnableFailed);
          return;
        }
        await notifier.setFloatingAssistantEnabled(true);
      } else {
        await platform.stopBubble();
        if (!mounted) {
          return;
        }
        await notifier.setFloatingAssistantEnabled(false);
      }
    } catch (_) {
      if (mounted) {
        showAppSnack(context, l10n.floatingAssistantEnableFailed);
      }
    } finally {
      if (mounted) {
        setState(() => _floatingBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final config = ref.watch(assistantConfigProvider);
    final notifier = ref.read(assistantConfigProvider.notifier);
    final floatingPlatform = ref.watch(floatingAssistantPlatformProvider);
    final llmAvailability = ref.watch(localLlmAvailabilityProvider);
    final llmMetrics = ref.watch(llmDiagnosticsProvider);

    return SheetScaffold(
      title: l10n.assistantSettingsTitle,
      trailing: IconButton(
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.close),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(l10n.assistantEngineMode, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<AiEngineMode>(
            showSelectedIcon: false,
            segments: <ButtonSegment<AiEngineMode>>[
              ButtonSegment<AiEngineMode>(
                value: AiEngineMode.builtInNlu,
                label: Text(l10n.assistantEngineBuiltIn),
              ),
              ButtonSegment<AiEngineMode>(
                value: AiEngineMode.hybridLocalLlm,
                label: Text(l10n.assistantEngineHybrid),
              ),
            ],
            selected: <AiEngineMode>{config.engineMode},
            onSelectionChanged: (sel) => notifier.setEngineMode(sel.first),
          ),
          const SizedBox(height: 8),
          Text(
            config.engineMode == AiEngineMode.builtInNlu
                ? l10n.assistantEngineBuiltInHint
                : l10n.assistantEngineHybridHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (config.engineMode == AiEngineMode.hybridLocalLlm) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    l10n.assistantLlmSection,
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    config.hasConfiguredLlmFile
                        ? '${l10n.assistantLlmAttached}: ${p.basename(config.localLlmModelPath)}'
                        : l10n.assistantLlmNotAttached,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    assistantLlmAvailabilityLabel(l10n, llmAvailability),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: llmAvailability == LocalLlmAvailability.ready
                          ? AppColors.incomeFor(theme.brightness)
                          : theme.colorScheme.error,
                    ),
                  ),
                  if (llmMetrics != null &&
                      config.hasConfiguredLlmFile) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      llmMetrics.error != null
                          ? l10n.assistantLlmLastError(llmMetrics.error!)
                          : l10n.assistantLlmLastRun(
                              '${llmMetrics.promptTokens ?? 0}',
                              '${llmMetrics.completionTokens ?? 0}',
                              llmMetrics.tokensPerSecond != null
                                  ? llmMetrics.tokensPerSecond!.toStringAsFixed(
                                      1,
                                    )
                                  : '—',
                              llmMetrics.maxRssBytes != null
                                  ? (llmMetrics.maxRssBytes! / (1024 * 1024))
                                        .toStringAsFixed(0)
                                  : '—',
                            ),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _pickLlmFile,
                          icon: const Icon(
                            Icons.folder_open_outlined,
                            size: 18,
                          ),
                          label: Text(l10n.assistantPickLlmFile),
                        ),
                      ),
                      if (config.hasConfiguredLlmFile) ...<Widget>[
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: l10n.clear,
                          onPressed: _busy
                              ? null
                              : () async {
                                  await notifier.clearLlmModel();
                                  ref
                                      .read(llmDiagnosticsProvider.notifier)
                                      .clear();
                                },
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  _ModelDownloadBox(
                    hint: l10n.assistantImportLlmHint,
                    models: ModelCatalog.llmModels,
                    onOpen: _openModelPage,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(l10n.assistantSttSection, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: config.hasConfiguredSttFiles
                  ? AppColors.incomeFor(theme.brightness)
                        .withValues(alpha: 0.08)
                  : theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: config.hasConfiguredSttFiles
                    ? AppColors.incomeFor(theme.brightness)
                          .withValues(alpha: 0.3)
                    : theme.colorScheme.outlineVariant,
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  config.hasConfiguredSttFiles
                      ? Icons.check_circle_outline
                      : Icons.mic_none_outlined,
                  color: config.hasConfiguredSttFiles
                      ? AppColors.incomeFor(theme.brightness)
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        config.hasConfiguredSttFiles
                            ? l10n.assistantVoiceReady
                            : l10n.assistantVoiceNotSet,
                        style: theme.textTheme.labelLarge,
                      ),
                      if (config.hasConfiguredSttFiles)
                        Text(
                          switch (config.sttModelType) {
                            OfflineSttModelType.whisper =>
                              '${p.basename(config.sttEncoderPath)} · ${p.basename(config.sttTokensPath)}',
                            OfflineSttModelType.tinyAsr =>
                              '${p.basename(config.sttSingleModelPath)} · TinyASR',
                            OfflineSttModelType.senseVoice ||
                            OfflineSttModelType.paraformer =>
                              '${p.basename(config.sttSingleModelPath)} · ${p.basename(config.sttTokensPath)}',
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(l10n.assistantSttLanguage, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: <ButtonSegment<String>>[
              ButtonSegment<String>(
                value: '',
                label: Text(l10n.assistantLangAuto),
              ),
              ButtonSegment<String>(value: 'ar', label: Text(l10n.arabic)),
              ButtonSegment<String>(value: 'en', label: Text(l10n.english)),
            ],
            selected: <String>{config.sttLanguage},
            onSelectionChanged: (sel) => notifier.setSttLanguage(sel.first),
          ),
          const SizedBox(height: 8),
          Text(
            config.sttModelType == OfflineSttModelType.tinyAsr
                ? l10n.assistantTinyAsrLanguageHint
                : l10n.assistantSttAccuracyHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          _ModelDownloadBox(
            hint: l10n.assistantModelDownloadsHint,
            models: ModelCatalog.sttModels,
            onOpen: _openModelPage,
          ),
          const SizedBox(height: 10),
          Text(
            l10n.assistantImportSttHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _pickAndImportSttFiles,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.audio_file_outlined),
            label: Text(l10n.assistantImportWhisper),
          ),
          if (Platform.isLinux ||
              Platform.isWindows ||
              Platform.isMacOS) ...<Widget>[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickLocalDirectoryDesktop,
              icon: const Icon(Icons.folder_outlined),
              label: Text(l10n.assistantImportFolder),
            ),
          ],
          if (config.hasConfiguredSttFiles) ...<Widget>[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _busy ? null : notifier.clearSttModels,
              icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
              label: Text(
                l10n.assistantClearModel,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ],
          if (floatingPlatform.isSupported) ...<Widget>[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Icon(
                      Icons.picture_in_picture_alt_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const SizedBox(height: 6),
                        Text(
                          l10n.floatingAssistantSection,
                          style: theme.textTheme.labelLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.floatingAssistantToggleHint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (_floatingBusy)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else
                    Switch(
                      key: const ValueKey('floating-assistant-switch'),
                      value: config.floatingAssistantEnabled,
                      onChanged: _busy ? null : _toggleFloatingAssistant,
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shows curated download-page links for one model family.
///
/// Rofin never fetches the page itself: tapping a link hands the HTTPS URL to
/// the system browser through an external-app intent.
class _ModelDownloadBox extends StatelessWidget {
  const _ModelDownloadBox({
    required this.hint,
    required this.models,
    required this.onOpen,
  });

  final String hint;
  final List<ModelCatalogEntry> models;
  final ValueChanged<ModelCatalogEntry> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).languageCode;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.download_outlined,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                l10n.assistantModelDownloadsTitle,
                style: theme.textTheme.labelLarge,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          for (final model in models) ...<Widget>[
            const SizedBox(height: 10),
            _ModelDownloadTile(
              model: model,
              locale: locale,
              onOpen: () => onOpen(model),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModelDownloadTile extends StatelessWidget {
  const _ModelDownloadTile({
    required this.model,
    required this.locale,
    required this.onOpen,
  });

  final ModelCatalogEntry model;
  final String locale;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final muted = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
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
                  model.name,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (model.recommended) ...<Widget>[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    l10n.assistantModelRecommended,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(model.description(locale), style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(
            '${model.sizeLabel} · ${model.languages(locale)} · '
            '${model.licenseLabel}',
            style: muted,
          ),
          const SizedBox(height: 2),
          Text(l10n.assistantModelFiles(model.files.join(', ')), style: muted),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: ValueKey('model-link-${model.id}'),
              onPressed: onOpen,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(l10n.assistantModelOpenPage),
            ),
          ),
        ],
      ),
    );
  }
}
