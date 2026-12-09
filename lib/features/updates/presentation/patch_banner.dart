import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/features/updates/presentation/update_failure_text.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A quiet strip at the top of the app that whispers what a background patch is
/// doing: downloading, preparing, or waiting for a restart.
///
/// Deliberately unobtrusive — no dialog, nothing to tap — the gate above the
/// router decides when it is visible and updates the status-bar padding to
/// match.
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
    final scheme = Theme.of(context).colorScheme;
    final busy = state.busy;

    final (IconData icon, String label) = switch (state.phase) {
      PatchPhase.checking => (Icons.cloud_sync_outlined, l10n.updatesChecking),
      PatchPhase.downloading => (
        Icons.cloud_download_outlined,
        l10n.patchDownloading,
      ),
      PatchPhase.applying => (Icons.autorenew, l10n.patchApplying),
      PatchPhase.failed => (
        Icons.error_outline,
        state.failureKind != null
            ? updateFailureText(l10n, state.failureKind!)
            : l10n.patchFailed,
      ),
      _ => (Icons.restart_alt, l10n.patchPendingRestart),
    };

    final progress = state.progress;

    return Material(
      color: scheme.primaryContainer,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(16.w, 7.h, 8.w, 7.h),
              child: Row(
                children: [
                  if (busy)
                    SizedBox(
                      width: 16.r,
                      height: 16.r,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.onPrimaryContainer,
                      ),
                    )
                  else
                    Icon(icon, size: 18.r, color: scheme.onPrimaryContainer),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w500,
                        color: scheme.onPrimaryContainer,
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
                          fontWeight: FontWeight.w600,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  if (!busy)
                    IconButton(
                      onPressed: onDismiss,
                      visualDensity: VisualDensity.compact,
                      iconSize: 18.r,
                      color: scheme.onPrimaryContainer,
                      icon: const Icon(Icons.close),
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
                color: scheme.primary,
                backgroundColor: scheme.onPrimaryContainer.withValues(
                  alpha: 0.15,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
