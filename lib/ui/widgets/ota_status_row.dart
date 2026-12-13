import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// «التحديثات السريعة» — what the OTA channel last said, in one honest
/// sentence, tappable to check again.
///
/// It exists because the channel was **invisible**: the only surface was the
/// progress strip, which shows a download in flight and a patch waiting for a
/// restart, so a check that decided "nothing for you" — or that was skipped
/// because a newer full release was available — left no trace at all. "The
/// update never arrived" and "the update was correctly declined" looked
/// identical, and a version name that does not move after a patch made it worse
/// still (owner's report, 2026-12-13).
///
/// `PatchState` already carried every fact for this (`supported`, `result`,
/// `checkedAt`, `acceptedSeq`, `runningSeq`, …) under a comment that said
/// *Profile → OTA status*; this is that surface.
class OtaStatusRow extends ConsumerWidget {
  /// Creates the row.
  const OtaStatusRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final patch = ref.watch(patchControllerProvider);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        // A manual check always answers: the strip shows its progress and its
        // failure, and the row's value changes with it.
        onTap: patch.busy
            ? null
            : () => ref.read(patchControllerProvider.notifier).checkNow(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 34,
                height: 34,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color:
                        (isDark
                                ? KhatwaColors.emeraldDark
                                : KhatwaColors.emerald)
                            .withValues(alpha: isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    LucideIcons.zap,
                    size: 17,
                    color: isDark
                        ? KhatwaColors.emeraldDark
                        : KhatwaColors.emerald,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.otaStatusTitle,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      otaStatusLine(l10n, patch),
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.6,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (patch.busy)
                KhatwaSpinner(color: muted, size: 16)
              else
                Icon(LucideIcons.refreshCw, size: 16, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The one sentence the row shows, derived from the state — pure, so it can be
/// tested without a widget or a network.
String otaStatusLine(AppLocalizations l10n, PatchState state) {
  if (!state.supported && state.phase == PatchPhase.idle) {
    // Before the first check `supported` is still false; only the finished
    // "not a host" answer means the build cannot take patches.
    return state.checkedAt == null && state.result == null
        ? l10n.otaStatusNever
        : l10n.otaStatusUnsupported;
  }
  switch (state.phase) {
    case PatchPhase.checking:
      return l10n.otaStatusChecking;
    case PatchPhase.downloading:
      return state.progress == null
          ? l10n.otaStatusDownloading
          : '${l10n.otaStatusDownloading} '
                '${(state.progress! * 100).round()}%';
    case PatchPhase.applying:
      return l10n.otaStatusApplying;
    case PatchPhase.pendingRestart:
      return l10n.otaStatusReady;
    case PatchPhase.failed:
      return l10n.otaStatusFailed;
    case PatchPhase.idle:
      // A patch that is running right now is the proof the channel works, and
      // the version name does not move for it — so say it.
      if (state.runningSeq != null) return l10n.otaStatusApplied;
      return state.checkedAt == null ? l10n.otaStatusNever : l10n.otaStatusIdle;
  }
}
