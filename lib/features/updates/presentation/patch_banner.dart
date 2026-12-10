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
/// Lucide glyphs, the design's 12–12.5px type, and a **rounded emerald→gold
/// progress bar** that glides to the real percentage and sweeps while a check
/// has no size yet. Deliberately unobtrusive — no dialog, nothing to confirm —
/// the gate above the router decides when it is visible and updates the
/// status-bar padding to match.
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
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(16.w, 9.h, 6.w, 10.h),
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w600,
                              color: t.pri,
                              height: 1.25,
                            ),
                          ),
                        ),
                        if (progress != null && busy)
                          Padding(
                            padding: EdgeInsetsDirectional.only(start: 8.w),
                            child: Text(
                              '${(progress * 100).round()}%',
                              style: TextStyle(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w800,
                                color: t.pri,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (busy) SizedBox(height: 7.h),
                    if (busy)
                      _PatchProgressBar(
                        value: progress,
                        tint: t.pri,
                        accent: t.gold2,
                      ),
                  ],
                ),
              ),
              if (!busy)
                IconButton(
                  onPressed: onDismiss,
                  visualDensity: VisualDensity.compact,
                  iconSize: 17.w,
                  color: t.pri,
                  icon: const Icon(Lu.x),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The strip's progress cue.
///
/// A rounded, inset bar: the track is the emerald ink at 16%, the fill is an
/// emerald→gold gradient that eases to the download's real percentage (so a
/// burst of bytes never makes it jump), and while the size is still unknown
/// (the check phase) it sweeps as an indeterminate bar. No shadow, no
/// full-width 1px line at the screen edge.
class _PatchProgressBar extends StatelessWidget {
  const _PatchProgressBar({
    required this.value,
    required this.tint,
    required this.accent,
  });

  /// Download progress in 0..1, or null when the size is unknown.
  final double? value;

  /// Track ink and the start of the fill gradient.
  final Color tint;

  /// The end of the fill gradient (the design's gold).
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final track = tint.withValues(alpha: 0.16);
    final radius = BorderRadius.circular(99);
    final progress = value;
    if (progress == null) {
      return ClipRRect(
        borderRadius: radius,
        child: LinearProgressIndicator(
          minHeight: 5.h,
          color: tint,
          backgroundColor: track,
        ),
      );
    }
    return SizedBox(
      height: 5.h,
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: track),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: progress),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              builder: (context, animated, _) => Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: animated,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: <Color>[tint, accent]),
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
}
