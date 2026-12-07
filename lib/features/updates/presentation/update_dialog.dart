import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the available release as a simple, branded dialog.
Future<void> showUpdateDialog(
  BuildContext context, {
  required UpdateManifest manifest,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _UpdateDialog(manifest: manifest),
  );
}

class _UpdateDialog extends ConsumerStatefulWidget {
  const _UpdateDialog({required this.manifest});

  final UpdateManifest manifest;

  @override
  ConsumerState<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<_UpdateDialog> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    final opened = await ref
        .read(updateControllerProvider.notifier)
        .openDownload(widget.manifest);
    if (!mounted) return;
    setState(() => _opening = false);
    if (opened) {
      Navigator.of(context).pop();
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).updateLaunchFailed)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final notes = widget.manifest.notes?.trim();

    return AlertDialog(
      title: Text(l10n.updateTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.updateAvailable(widget.manifest.versionName)),
          const SizedBox(height: 12),
          Text(
            l10n.updateWhatsNew,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: SingleChildScrollView(
              child: Text(
                notes == null || notes.isEmpty ? l10n.updateNoNotes : notes,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _opening ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.updateLater),
        ),
        TextButton(
          onPressed: _opening
              ? null
              : () async {
                  await ref.read(updateControllerProvider.notifier).skip();
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: Text(l10n.updateSkip),
        ),
        FilledButton(
          onPressed: _opening ? null : () => unawaited(_open()),
          child: Text(l10n.updateNow),
        ),
      ],
    );
  }
}
