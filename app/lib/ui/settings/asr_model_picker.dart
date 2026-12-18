// The transcription model picker: a settings row naming the chosen model, and
// a sheet where one of the catalog models or an import is chosen, or files of
// one's own are brought in. The card below the row shows the chosen model's
// download state and its actions.

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/streaming_asr_model_state.dart';
import '../../state/voice_model_state.dart' show voiceModelMegabytes;
import '../../voice/streaming_asr_model.dart';
import '../common/app_dialog.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'settings_widgets.dart';

class AsrModelPickerTile extends ConsumerWidget {
  const AsrModelPickerTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final models = ref.watch(streamingAsrModelProvider);
    return SettingsTile(
      key: const ValueKey('speech-live-model-picker'),
      title: context.l10n.speechLiveModelTitle,
      value: Flexible(child: Text(models.selected?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis)),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        builder: (sheet) => const AsrModelSheet(),
      ),
    );
  }
}

class AsrModelSheet extends ConsumerWidget {
  const AsrModelSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final models = ref.watch(streamingAsrModelProvider);
    final controller = ref.read(streamingAsrModelProvider.notifier);
    final selected = models.selected;
    final offline = selected != null && selected.kind != AsrModelKind.zipformer;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.speechLiveModelPickerTitle, style: settingsTitleStyle(context)),
            const SizedBox(height: 6),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final entry in models.entries)
                    _ModelRow(
                      entry: entry,
                      selected: entry.id == models.selectedId,
                      onTap: () {
                        unawaited(controller.select(entry.id));
                        Navigator.pop(context);
                      },
                    ),
                ],
              ),
            ),
            if (offline) ...[
              const SizedBox(height: 6),
              Text(
                l10n.speechLiveModelOfflineNote,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: DshColors.of(context).textTertiary),
              ),
            ],
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('speech-live-model-import'),
              onPressed: () => unawaited(_import(context, ref)),
              icon: const Icon(AppIcons.add, size: 18),
              label: Text(l10n.speechLiveModelImport),
            ),
          ],
        ),
      ),
    );
  }

  /// Picks the model's files, then lets the import speak for itself: the sheet
  /// closes first, so its result is a dialog over the settings page.
  static Future<void> _import(BuildContext context, WidgetRef ref) async {
    final result = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['onnx', 'txt']);
    final paths = [for (final file in result) ?file.path];
    if (paths.isEmpty || !context.mounted) return;
    Navigator.pop(context);
    try {
      await ref.read(streamingAsrModelProvider.notifier).importFiles([for (final path in paths) File(path)]);
    } on Object catch (error) {
      if (!context.mounted) return;
      final l10n = context.l10n;
      await showAppDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(l10n.speechLiveModelImportFailed),
          content: Text('$error'),
          actions: [FilledButton(onPressed: () => Navigator.pop(dialog), child: Text(l10n.commonClose))],
        ),
      );
    }
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({required this.entry, required this.selected, required this.onTap});

  final StreamingAsrModelEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final status = switch (entry.state.status) {
      StreamingAsrModelStatus.ready => l10n.voiceModelReady,
      StreamingAsrModelStatus.downloading => '${(entry.state.fraction * 100).floor()}%',
      StreamingAsrModelStatus.verifying => l10n.voiceModelPreparing,
      StreamingAsrModelStatus.failed => l10n.voiceModelFailed,
      _ => '',
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        selected ? AppIcons.radioOn : AppIcons.radioOff,
        size: 24,
        color: selected ? theme.colorScheme.primary : colors.textTertiary,
      ),
      title: Text(entry.name),
      subtitle: Text('${entry.languages} · ${voiceModelMegabytes(entry.totalBytes)}'),
      trailing: status.isEmpty ? null : Text(status, style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary)),
      onTap: onTap,
    );
  }
}