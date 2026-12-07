import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/ai/ai_models.dart';
import '../../core/ai/assistant_settings.dart';
import '../../core/ai/local_model_manager.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/common.dart';
import 'assistant_controller.dart';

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
        showAppSnack(context, l10n.assistantLlmAttached);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final config = ref.watch(assistantConfigProvider);
    final notifier = ref.read(assistantConfigProvider.notifier);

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
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _pickLlmFile,
                          icon: const Icon(Icons.folder_open_outlined, size: 18),
                          label: Text(l10n.assistantPickLlmFile),
                        ),
                      ),
                      if (config.hasConfiguredLlmFile) ...<Widget>[
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: l10n.clear,
                          onPressed: _busy ? null : notifier.clearLlmModel,
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ],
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
                  ? AppColors.incomeFor(theme.brightness).withValues(alpha: 0.08)
                  : theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: config.hasConfiguredSttFiles
                    ? AppColors.incomeFor(theme.brightness).withValues(alpha: 0.3)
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
                          config.sttModelType == OfflineSttModelType.whisper
                              ? '${p.basename(config.sttEncoderPath)} · ${p.basename(config.sttTokensPath)}'
                              : '${p.basename(config.sttSingleModelPath)} · ${p.basename(config.sttTokensPath)}',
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
              ButtonSegment<String>(
                value: 'ar',
                label: Text(l10n.arabic),
              ),
              ButtonSegment<String>(
                value: 'en',
                label: Text(l10n.english),
              ),
            ],
            selected: <String>{config.sttLanguage},
            onSelectionChanged: (sel) => notifier.setSttLanguage(sel.first),
          ),
          const SizedBox(height: 14),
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
          if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) ...<Widget>[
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
        ],
      ),
    );
  }
}
