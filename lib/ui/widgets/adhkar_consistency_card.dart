import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/adhkar_stats.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Every dhikr category except du'a in the Statistics screen.
///
/// A compact table: one row per category (morning, evening, sleep, after
/// prayer, waking), two aligned numbers (current streak and completed days).
/// The numbers are the server's own `my_adhkar_stats` row — real completed
/// Damascus days only — and the card follows Khatwa's token/typo language,
/// RTL, light/dark and large text scales.
class AdhkarConsistencyCard extends StatelessWidget {
  /// Creates the card from real server stats.
  const AdhkarConsistencyCard({required this.stats, super.key});

  /// The member's own dhikr-category stats.
  final AdhkarStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final rows = <_CategoryRowData>[
      _CategoryRowData(
        id: 'morning',
        title: l10n.adhkarMorning,
        icon: Lu.sunrise,
        iconColor: t.goldText,
        streak: stats.morningStreak,
        days: stats.morningDays,
      ),
      _CategoryRowData(
        id: 'evening',
        title: l10n.adhkarEvening,
        icon: Lu.moon,
        iconColor: t.pri,
        streak: stats.eveningStreak,
        days: stats.eveningDays,
      ),
      _CategoryRowData(
        id: 'sleep',
        title: l10n.adhkarSleep,
        icon: Lu.clock,
        iconColor: t.pri,
        streak: stats.sleepStreak,
        days: stats.sleepDays,
      ),
      _CategoryRowData(
        id: 'after_prayer',
        title: l10n.adhkarAfterPrayer,
        icon: Lu.bookOpen,
        iconColor: t.goldText,
        streak: stats.afterPrayerStreak,
        days: stats.afterPrayerDays,
      ),
      _CategoryRowData(
        id: 'waking',
        title: l10n.adhkarMisc,
        icon: Lu.sun,
        iconColor: t.goldText,
        streak: stats.wakingStreak,
        days: stats.wakingDays,
      ),
    ];
    return Container(
      key: const ValueKey('adhkar_stats_card'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 10),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Lu.sparkles, size: 18, color: t.goldText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.adhkarStatsTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
          if (stats.isEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              l10n.adhkarStatsEmpty,
              style: TextStyle(
                fontSize: 12,
                height: 1.55,
                color: t.muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, end: 2),
            child: Row(
              children: <Widget>[
                const Expanded(flex: 5, child: SizedBox.shrink()),
                Expanded(
                  flex: 3,
                  child: Text(
                    l10n.adhkarStatsStreakLabel,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                      color: t.muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 3,
                  child: Text(
                    l10n.adhkarStatsDaysLabel,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                      color: t.muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < rows.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, thickness: 1, color: t.line),
            _CategoryRow(row: rows[i]),
          ],
        ],
      ),
    );
  }
}

class _CategoryRowData {
  const _CategoryRowData({
    required this.id,
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.streak,
    required this.days,
  });

  final String id;
  final String title;
  final IconData icon;
  final Color iconColor;
  final int streak;
  final int days;
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.row});

  final _CategoryRowData row;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      key: ValueKey('adhkar_stats_${row.id}'),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 5,
            child: Row(
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: t.soft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(row.icon, size: 16, color: row.iconColor),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    row.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                      color: t.ink,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              '${row.streak}',
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: t.ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            flex: 3,
            child: Text(
              '${row.days}',
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: t.goldText,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Exact-geometry loading placeholder for [AdhkarConsistencyCard].
class AdhkarConsistencySkeleton extends StatelessWidget {
  /// Creates the placeholder.
  const AdhkarConsistencySkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    Widget line(double width) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: KhatwaSkeleton.line(width: width),
    );
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 10),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          line(120),
          const SizedBox(height: 12),
          for (var i = 0; i < 5; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, thickness: 1, color: t.line),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: <Widget>[
                  Expanded(flex: 5, child: line(115)),
                  Expanded(flex: 3, child: Center(child: line(28))),
                  const SizedBox(width: 4),
                  Expanded(flex: 3, child: Center(child: line(28))),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
