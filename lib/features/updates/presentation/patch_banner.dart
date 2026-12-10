import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/features/updates/presentation/update_failure_text.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// A quiet strip at the top of the app that whispers what a background patch is
/// doing: downloading, preparing, or waiting for a restart.
///
/// Restyled to the approved design: the soft emerald tint with emerald ink,
/// Lucide glyphs and the design's 12–12.5px type. Deliberately unobtrusive —
/// no dialog, nothing to tap — the gate above the router decides when it is
/// visible and updates the status-bar padding to match.
class PatchProgressBanner extends StatelessWidget {
  /// Creates the banner.
  const PatchProgressBanner({
    required this.state,
    required this.onDismiss,
    super.key,
  });

  /// The current patch state; picks the icon, label and progress.
  final PatchState state;

  /// Called when the user dismisses the "ready to apply" message.
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final busy = state.busy;

    final (IconData icon, String label) = switch (state.phase) {
      PatchPhase.checking => (Lu.refreshCw, l10n.updatesChecking),
      PatchPhase.downloading => (Lu.cloudDownload, l10n.patchDownloading),
      PatchPhase.applying => (Lu.rotateCw, l10n.patchApplying),
      PatchPhase.failed => (
        Lu.circleAlert,
        state.failureKind != null
            ? updateFailureText(l10n, state.failureKind!)
            : l10n.patchFailed,
      ),
      _ => (Lu.circleCheck, l10n.patchPendingRestart),
    };

    final progress = state.progress;

    return Material(
      color: t.soft,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(16.w, 8.h, 8.w, 8.h),
              child: Row(
                children: <Widget>[
                  if (busy)
                    SizedBox(
                      width: 15.w,
                      height: 15.w,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: t.pri,
                      ),
                    )
                  else
                    Icon(icon, size: 17.w, color: t.pri),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: t.pri,
                        height: 1.3,
                      ),
                    ),
                  ),
                  if (progress != null && busy)
                    Padding(
                      padding: EdgeInsetsDirectional.only(end: 6.w),
                      child: Text(
                        '${(progress * 100).round()}%',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: t.pri,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  if (!busy)
                    IconButton(
                      onPressed: onDismiss,
                      visualDensity: VisualDensity.compact,
                      iconSize: 17.w,
                      color: t.pri,
                      icon: const Icon(Lu.x),
                      tooltip: MaterialLocalizations.of(context)
                          .closeButtonTooltip,
                    ),
                ],
              ),
            ),
            if (progress != null && busy)
              LinearProgressIndicator(
                value: progress,
                minHeight: 2.h,
                color: t.pri,
                backgroundColor: t.pri.withValues(alpha: 0.15),
              ),
          ],
        ),
      ),
    );
  }
}
