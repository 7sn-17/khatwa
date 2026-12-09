import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the available release as a designed card: installed version → new
/// version, the release notes scrollable, and one download button.
Future<void> showUpdateDialog(
  BuildContext context, {
  required UpdateManifest manifest,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.45),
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

  Future<void> _skip() async {
    await ref.read(updateControllerProvider.notifier).skip();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final notes = widget.manifest.notes?.trim();
    // The design shows the transition, not a sentence: `installed → new`.
    final installed = ref.watch(installedVersionProvider).value;

    return Dialog(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(horizontal: 22.w, vertical: 32.h),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KhatwaRadii.panel.r),
        side: BorderSide(color: t.line),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420.r),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(18.w, 16.h, 10.w, 0),
              child: Row(
                children: <Widget>[
                  const IconTile(icon: Lu.download, tone: TileTone.gold),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Text(
                      l10n.updateTitle,
                      style: KhatwaText.dialogTitle(t.ink),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    iconSize: 18.w,
                    color: t.muted,
                    icon: const Icon(Lu.x),
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(18.w, 16.h, 18.w, 0),
              child: _VersionTransition(
                from: installed?.label ?? '—',
                to: widget.manifest.versionName,
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(18.w, 18.h, 18.w, 6.h),
              child: Text(
                l10n.updateWhatsNew,
                style: KhatwaText.rowTitle(t.ink),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 220.h),
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(18.w, 0, 18.w, 0),
                child: SingleChildScrollView(
                  child: Text(
                    notes == null || notes.isEmpty ? l10n.updateNoNotes : notes,
                    style: KhatwaText.body(t.muted),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(18.w, 18.h, 18.w, 8.h),
              child: FilledButton(
                onPressed: _opening ? null : () => unawaited(_open()),
                style: FilledButton.styleFrom(
                  minimumSize: Size(48, 50.h),
                  backgroundColor: t.gold,
                  foregroundColor: const Color(0xFF231A05),
                ),
                child: _opening
                    ? SizedBox(
                        width: 18.w,
                        height: 18.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF231A05),
                        ),
                      )
                    : Text(
                        l10n.updateDownload,
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(10.w, 0, 10.w, 8.h),
              child: Row(
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.updateLater),
                  ),
                  TextButton(onPressed: _skip, child: Text(l10n.updateSkip)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `current  ←  new`, right-to-left, in the design's pill language.
class _VersionTransition extends StatelessWidget {
  const _VersionTransition({required this.from, required this.to});

  final String from;
  final String to;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 12.h),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
        border: Border.all(color: t.line),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          _VersionPill(text: from, muted: true),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 10.w),
            child: Icon(Lu.chevronLeft, size: 18.w, color: t.gold),
          ),
          _VersionPill(text: to, muted: false),
        ],
      ),
    );
  }
}

class _VersionPill extends StatelessWidget {
  const _VersionPill({required this.text, required this.muted});

  final String text;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: muted ? t.soft : t.pri,
        borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13.sp,
          fontWeight: FontWeight.w700,
          color: muted ? t.muted : Theme.of(context).colorScheme.onPrimary,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
