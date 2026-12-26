import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/adhkar_stats.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Morning/evening adhkar consistency in the Profile/Statistics area.
///
/// The numbers are the server's own `my_adhkar_stats` row — real completed
/// Damascus days only — and the card follows the Profile's soft-surface
/// language (radius 18, token colours, RTL, wrapping at large text scales).
class AdhkarConsistencyCard extends StatelessWidget {
  /// Creates the card from real server stats.
  const AdhkarConsistencyCard({required this.stats, super.key});

  /// The member's own morning/evening stats.
  final AdhkarStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Container(
      key: const ValueKey('adhkar_stats_card'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(18),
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
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
          if (stats.isEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              l10n.adhkarStatsEmpty,
              style: TextStyle(
                fontSize: 12,
                height: 1.6,
                color: t.muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          const SizedBox(height: 10),
          _CategoryBlock(
            key: const ValueKey('adhkar_stats_morning'),
            title: l10n.adhkarMorning,
            icon: Lu.sun,
            iconColor: t.goldText,
            streak: stats.morningStreak,
            days: stats.morningDays,
            streakLabel: l10n.adhkarStatsStreakLabel,
            daysLabel: l10n.adhkarStatsDaysLabel,
          ),
          const SizedBox(height: 8),
          _CategoryBlock(
            key: const ValueKey('adhkar_stats_evening'),
            title: l10n.adhkarEvening,
            icon: Lu.moon,
            iconColor: t.pri,
            streak: stats.eveningStreak,
            days: stats.eveningDays,
            streakLabel: l10n.adhkarStatsStreakLabel,
            daysLabel: l10n.adhkarStatsDaysLabel,
          ),
        ],
      ),
    );
  }
}

class _CategoryBlock extends StatelessWidget {
  const _CategoryBlock({
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.streak,
    required this.days,
    required this.streakLabel,
    required this.daysLabel,
    super.key,
  });

  final String title;
  final IconData icon;
  final Color iconColor;
  final int streak;
  final int days;
  final String streakLabel;
  final String daysLabel;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: t.soft,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 16, color: iconColor),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _Stat(value: streak, label: streakLabel),
                ),
                Container(width: 1, color: t.line),
                Expanded(
                  child: _Stat(value: days, label: daysLabel),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          '$value',
          maxLines: 1,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: t.ink,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            height: 1.3,
            color: t.muted,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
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
    Widget block() => Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          line(120),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(child: Center(child: line(46))),
              Container(width: 1, height: 30, color: t.line),
              Expanded(child: Center(child: line(46))),
            ],
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          line(110),
          const SizedBox(height: 12),
          block(),
          const SizedBox(height: 8),
          block(),
        ],
      ),
    );
  }
}
