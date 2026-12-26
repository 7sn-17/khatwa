import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/badges.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the one badge explanation card from anywhere a badge is shown.
///
/// [progress] comes from Statistics (`my_badge_stats`); [earned] is used by
/// profile grids where only earned badges are known. It always explains the
/// badge's meaning and how to get it, and shows the real remaining progress
/// when the server supplied a target.
Future<void> showBadgeInfoDialog(
  BuildContext context, {
  required BadgeDef badge,
  BadgeProgressData? progress,
  EarnedBadgeData? earned,
}) => showKhatwaDialog<void>(
  context,
  barrierLabel: AppLocalizations.of(context).close,
  builder: (_) =>
      BadgeInfoDialog(badge: badge, progress: progress, earned: earned),
);

/// The badge explanation dialog body.
class BadgeInfoDialog extends StatelessWidget {
  /// Creates the dialog.
  const BadgeInfoDialog({
    required this.badge,
    this.progress,
    this.earned,
    super.key,
  });

  /// The badge being explained.
  final BadgeDef badge;

  /// Server progress row (Statistics); null on earned-only profile grids.
  final BadgeProgressData? progress;

  /// Earned-only row (profile grids); used when [progress] is null.
  final EarnedBadgeData? earned;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final p = progress;
    final e = earned;
    final isEarned = p?.earned ?? e != null;
    final isCurrent = p?.current ?? e?.current ?? false;
    final count = p?.count ?? e?.count ?? 0;
    final target = p?.target;
    final current = p?.progress ?? 0;
    final remaining = target == null ? 0 : (target - current).clamp(0, target);
    final ratio = target == null || target <= 0
        ? 0.0
        : (current / target).clamp(0.0, 1.0);

    final stateLabel = isEarned
        ? (isCurrent
              ? l10n.badgeInfoCurrent
              : badge.repeatable && count > 1
              ? l10n.statsBadgeCount(count)
              : l10n.badgeInfoEarned)
        : l10n.badgeInfoLocked;

    return KhatwaDialogCard(
      icon: LucideIcons.award,
      title: badge.name,
      subtitle: badge.description,
      closeLabel: l10n.close,
      onClose: () => Navigator.of(context).maybePop(),
      child: Column(
        key: ValueKey<String>('badge_info_${badge.id}'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(child: BadgeMedal(badge, size: 112, locked: !isEarned)),
          const SizedBox(height: 8),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: isEarned ? t.soft : t.card,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: isEarned ? t.gold.withValues(alpha: 0.45) : t.line,
                ),
              ),
              child: Text(
                stateLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: isEarned ? t.goldText : t.muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _InfoBlock(title: l10n.badgeInfoMeaning, text: badge.description),
          const SizedBox(height: 10),
          _InfoBlock(title: l10n.badgeInfoHowTo, text: badge.howTo),
          if (target != null) ...<Widget>[
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.badgeInfoProgress,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                Text(
                  l10n.statsBadgeProgress(current, target),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isEarned ? t.goldText : t.muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: SizedBox(
                height: 8,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    ColoredBox(color: t.soft),
                    FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: ratio,
                      child: ColoredBox(color: isEarned ? t.gold : t.pri),
                    ),
                  ],
                ),
              ),
            ),
            if (!isEarned && remaining > 0) ...<Widget>[
              const SizedBox(height: 7),
              Text(
                l10n.badgeInfoRemaining(remaining),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: t.muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ],
          const SizedBox(height: 16),
          KhatwaButton(
            label: l10n.done,
            expand: true,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }
}

class _InfoBlock extends StatelessWidget {
  const _InfoBlock({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: t.muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.5,
              color: t.ink,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}
