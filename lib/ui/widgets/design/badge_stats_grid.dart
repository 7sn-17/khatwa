import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/badge_info_dialog.dart';
import 'package:khatwa/ui/widgets/design/badges.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// All 16 badges in the three statistics groups (المواسم، كل الأوقات،
/// الإنجازات), with locked state and progress.
class BadgeStatsGroups extends StatelessWidget {
  /// Creates the groups.
  const BadgeStatsGroups({required this.stats, super.key});

  /// The server rows, one per badge.
  final List<BadgeProgressData> stats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final byId = {for (final row in stats) row.badgeId: row};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          title: l10n.statsBadgesSeasons,
          badges: KhatwaBadges.ofKind(BadgeKind.season),
          byId: byId,
          l10n: l10n,
          t: t,
        ),
        const SizedBox(height: 16),
        _Group(
          title: l10n.statsBadgesAllTime,
          badges: KhatwaBadges.ofKind(BadgeKind.allTime),
          byId: byId,
          l10n: l10n,
          t: t,
        ),
        const SizedBox(height: 16),
        _Group(
          title: l10n.statsBadgesAchievements,
          badges: KhatwaBadges.ofKind(BadgeKind.achievement),
          byId: byId,
          l10n: l10n,
          t: t,
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({
    required this.title,
    required this.badges,
    required this.byId,
    required this.l10n,
    required this.t,
  });

  final String title;
  final List<BadgeDef> badges;
  final Map<String, BadgeProgressData> byId;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < badges.length; i += 3) {
      final count = i + 3 > badges.length ? badges.length - i : 3;
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + 3 < badges.length ? 8 : 0),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < 3; j++) ...[
                  if (j > 0) const SizedBox(width: 8),
                  Expanded(
                    child: j < count
                        ? _BadgeStatCard(
                            badge: badges[i + j],
                            data: byId[badges[i + j].id],
                            l10n: l10n,
                            t: t,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: t.pri,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
        const SizedBox(height: 8),
        ...rows,
      ],
    );
  }
}

class _BadgeStatCard extends StatelessWidget {
  const _BadgeStatCard({
    required this.badge,
    required this.data,
    required this.l10n,
    required this.t,
  });

  final BadgeDef badge;
  final BadgeProgressData? data;
  final AppLocalizations l10n;
  final KhatwaTokens t;

  @override
  Widget build(BuildContext context) {
    final earned = data?.earned ?? false;
    final current = data?.current ?? false;
    final target = data?.target;
    final progress = data?.progress ?? 0;
    final count = data?.count ?? 0;
    final String stateLabel;
    if (earned) {
      if (current) {
        stateLabel = l10n.statsBadgeCurrent;
      } else if (badge.repeatable) {
        stateLabel = l10n.statsBadgeCount(count < 1 ? 1 : count);
      } else {
        stateLabel = l10n.statsBadgeEarned;
      }
    } else if (target != null) {
      stateLabel = l10n.statsBadgeProgress(progress, target);
    } else {
      stateLabel = l10n.statsBadgeLocked;
    }

    return KhatwaPressScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showBadgeInfoDialog(context, badge: badge, progress: data),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: earned && badge.kind == BadgeKind.allTime
                ? (t.isDark ? t.soft : KhatwaColors.goldSoft)
                : t.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: earned ? t.gold.withValues(alpha: 0.45) : t.line,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BadgeMedal(badge, size: 74, locked: !earned),
              const SizedBox(height: 2),
              Text(
                badge.name,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                  color: earned ? t.ink : t.muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                stateLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                  color: earned ? t.goldText : t.muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
