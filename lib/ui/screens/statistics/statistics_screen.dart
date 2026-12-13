import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/points_breakdown.dart';
import 'package:khatwa/ui/widgets/hero_arc.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The mushaf's page count: `pagesRead % 604` is the khatmah progress.
const int _mushafPages = 604;

/// The one read behind the screen: the last 180 Damascus days, oldest first.
const int _statsDays = 180;

enum _Period { week, month, all }

/// A stable key for one Damascus day (year, month and day), so a chart looks
/// up a day's row by the day it describes instead of comparing clocks.
int _dayKey(DateTime day) => day.year * 10000 + day.month * 100 + day.day;

/// The week's labels, exactly as the design's week chart and the Today strip
/// use them: Sunday → Friday and then «اليوم», the last of the seven days.
List<String> _weekLabels(AppLocalizations l10n) => <String>[
  l10n.sunday,
  l10n.monday,
  l10n.tuesday,
  l10n.wednesday,
  l10n.thursday,
  l10n.friday,
  l10n.today,
];

/// Sums the pages read across [length] days of [days], starting at [start].
int _sumPages(List<DateTime> days, int start, int length, Map<int, int> pages) {
  var total = 0;
  for (var i = start; i < start + length; i++) {
    total += pages[_dayKey(days[i])] ?? 0;
  }
  return total;
}

/// One heat cell's level (0 empty, 1..3 page bands, 4 freeze) from the real
/// day: a freeze is 4, an unassigned day is 0, a finished day with no scored
/// pages is 1, and a read day sits in one of two higher bands.
int _heatLevel({
  required DayStatus status,
  required int pagesRead,
  required bool froze,
}) {
  if (froze || status == DayStatus.frozen) return 4;
  if (status == DayStatus.none) return 0;
  if (pagesRead <= 0) return status == DayStatus.finished ? 1 : 0;
  return pagesRead < 5 ? 2 : 3;
}

/// A group row's meta tail: how many of the group finished today, or «—» when
/// that count is not known — never an invented 0/0.
String _groupMeta(
  AppLocalizations l10n,
  ({int memberCount, int doneCount})? counts,
) => counts == null
    ? '—'
    : l10n.doneOfTotal(counts.doneCount, counts.memberCount);

/// Statistics — the member's own history, from the real providers.
///
/// Everything here is real: lifetime pages and points from `my_totals`, the
/// freeze count from `my_freeze`, the personal streak from the shown group's
/// day view, and the chart, heatmap and consistency from one read of the last
/// 180 Damascus days (`my_stats`). Nothing is invented — a number that cannot
/// be measured shows «—», never a 0.
///
/// Layout follows the approved design: subhead (back + «إحصائياتي» +
/// «ثباتك وصفحاتك عبر مجموعاتك»); emerald hero (gradient, decorative ring,
/// count-up pages, «تعادل N% من المصحف كاملاً», flame chip, gold bar, the
/// remaining-pages line); KPI grid (lifetime points / freezes / consistency);
/// period mini-segment (الأسبوع/الشهر/الكل) that re-computes the chart; panel
/// «صفحاتك» with real bars (week: the last 7 days, month: 4 weekly buckets,
/// all: 6 monthly buckets); panel «الانتظام خلال 28 يوماً» with the 28-cell
/// heatmap and its legend; panel «مجموعاتك وختماتها» with per-group rows;
/// panel «شاراتك» with the badges a real number can judge.
///
/// Flat like the HTML: panels have a 1px border and no shadow; only the
/// selected period pill has the HTML's soft shadow. Tapping a group row opens
/// that group (via [onGroupTap]).
class StatisticsScreen extends ConsumerStatefulWidget {
  const StatisticsScreen({
    super.key,
    this.onGroupTap,
    this.onCreateGroup,
    this.onDiscoverGroups,
  });

  final ValueChanged<UiGroup>? onGroupTap;
  final VoidCallback? onCreateGroup;
  final VoidCallback? onDiscoverGroups;

  @override
  ConsumerState<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends ConsumerState<StatisticsScreen> {
  _Period _period = _Period.week;

  /// Re-reads every provider the screen draws from (the error state's retry).
  void _retry() {
    ref
      ..invalidate(myTotalsProvider)
      ..invalidate(myFreezeProvider)
      ..invalidate(myStatsProvider(_statsDays))
      ..invalidate(myGroupsProvider)
      ..invalidate(groupsTodayProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;

    // The reads behind the screen. `myGroups` is keepAlive and the shell
    // already watches `groupsToday` for its red dot, so neither adds a request.
    final totalsAsync = ref.watch(myTotalsProvider);
    final freezeAsync = ref.watch(myFreezeProvider);
    final statsAsync = ref.watch(myStatsProvider(_statsDays));
    final groupsAsync = ref.watch(myGroupsProvider);
    final countsAsync = ref.watch(groupsTodayProvider);

    final totals = totalsAsync.value;
    final freeze = freezeAsync.value;
    final stats = statsAsync.value;
    final groups = groupsAsync.value;
    final counts = countsAsync.value;
    final ready =
        totals != null &&
        freeze != null &&
        stats != null &&
        groups != null &&
        counts != null;
    final failed =
        !ready &&
        (totalsAsync.hasError ||
            freezeAsync.hasError ||
            statsAsync.hasError ||
            groupsAsync.hasError ||
            countsAsync.hasError);

    final rows = <Widget>[
      _Subhead(
        title: l10n.myStatistics,
        subtitle: l10n.myStatisticsSub,
        onBack: () => Navigator.of(context).maybePop(),
      ),
      const SizedBox(height: 10),
    ];

    if (failed) {
      rows.add(
        _StatsError(
          message: l10n.errorGeneric,
          retryLabel: l10n.retry,
          onRetry: _retry,
          cardColor: card,
          lineColor: line,
          inkColor: ink,
          mutedColor: muted,
          priColor: pri,
        ),
      );
    } else if (!ready) {
      rows.add(_StatsLoading(priColor: pri));
    } else {
      final myTotals = totals;
      final myFreeze = freeze;
      final statList = stats;
      final groupList = groups;
      final countList = counts;
      final hasData =
          statList.isNotEmpty &&
          (myTotals.pagesRead > 0 ||
              myTotals.points > 0 ||
              statList.any((s) => s.status != DayStatus.none));

      if (!hasData) {
        rows.add(
          _StatsEmpty(
            cardColor: card,
            lineColor: line,
            priColor: pri,
            mutedColor: muted,
            inkColor: ink,
            onCreateGroup: widget.onCreateGroup,
            onDiscoverGroups: widget.onDiscoverGroups,
          ),
        );
      } else {
        final pagesRead = myTotals.pagesRead;
        final pct = (pagesRead % _mushafPages * 100 / _mushafPages).round();
        final remaining = _mushafPages - (pagesRead % _mushafPages);

        // The personal streak is the shown group's server value; with no group
        // there is no streak, so it stays null and the UI draws «—».
        final account = ref.watch(accountUserProvider);
        final currentGroup = ref.watch(currentGroupProvider).value;
        int? streak;
        if (currentGroup != null) {
          final members =
              ref.watch(groupDayProvider(currentGroup.id)).value ?? const [];
          for (final member in members) {
            if (member.userId == account?.id) {
              streak = member.personalStreak;
              break;
            }
          }
        }

        // Index the read days by date once; every chart looks its days up here
        // instead of scanning the list.
        final pagesByDay = <int, int>{};
        final statusByDay = <int, DayStatus>{};
        final frozeByDay = <int, bool>{};
        for (final day in statList) {
          final key = _dayKey(day.day);
          pagesByDay[key] = day.pagesRead;
          statusByDay[key] = day.status;
          frozeByDay[key] = day.froze;
        }
        final lastDay = statList.last.day;
        // [count] Damascus days ending with the last read day (today).
        List<DateTime> back(int count) => <DateTime>[
          for (var i = count - 1; i >= 0; i--)
            DateTime(lastDay.year, lastDay.month, lastDay.day - i),
        ];
        final days7 = back(7);
        final days28 = back(28);
        final days180 = back(_statsDays);

        final series = switch (_period) {
          _Period.week => (
            labels: _weekLabels(l10n),
            values: <int>[
              for (final day in days7) pagesByDay[_dayKey(day)] ?? 0,
            ],
            days: 7,
            unit: 'صفحة هذا الأسبوع',
          ),
          _Period.month => (
            labels: const <String>[
              'قبل 3 أسابيع',
              'قبل أسبوعين',
              'الأسبوع الماضي',
              'هذا الأسبوع',
            ],
            values: <int>[
              for (var b = 0; b < 4; b++)
                _sumPages(days28, b * 7, 7, pagesByDay),
            ],
            days: 28,
            unit: 'صفحة في 4 أسابيع',
          ),
          _Period.all => (
            labels: const <String>[
              'قبل 5 أشهر',
              'قبل 4 أشهر',
              'قبل 3 أشهر',
              'قبل شهرين',
              'الشهر الماضي',
              'هذا الشهر',
            ],
            values: <int>[
              for (var b = 0; b < 6; b++)
                _sumPages(days180, b * 30, 30, pagesByDay),
            ],
            days: _statsDays,
            unit: 'صفحة منذ بدايتك',
          ),
        };
        final total = series.values.fold<int>(0, (a, v) => a + v);
        final maxValue = series.values.fold<int>(1, (m, v) => v > m ? v : m);
        // HTML: Math.round(avg*10)/10 — a whole result prints without the
        // decimal ("12", not "12.0").
        final avgRounded = ((total / series.days) * 10).round() / 10;
        final avg = avgRounded == avgRounded.truncateToDouble()
            ? '${avgRounded.truncate()}'
            : '$avgRounded';

        final heatLevels = <int>[
          for (final day in days28)
            _heatLevel(
              status: statusByDay[_dayKey(day)] ?? DayStatus.none,
              pagesRead: pagesByDay[_dayKey(day)] ?? 0,
              froze: frozeByDay[_dayKey(day)] ?? false,
            ),
        ];

        // Consistency over the same 28 days: finished days over the days that
        // had an assignment at all; with no assignment there is no percentage.
        var assignedDays = 0;
        var completedDays = 0;
        for (final day in days28) {
          final status = statusByDay[_dayKey(day)];
          if (status == null || status == DayStatus.none) continue;
          assignedDays++;
          if (status == DayStatus.finished) completedDays++;
        }
        final consistency = assignedDays == 0
            ? null
            : (completedDays / assignedDays * 100).round();

        final countsById = <String, ({int memberCount, int doneCount})>{
          for (final c in countList)
            c.groupId: (memberCount: c.memberCount, doneCount: c.doneCount),
        };
        final mappedGroups = <UiGroup>[
          for (final group in groupList)
            uiGroup(
              group: group,
              memberCount: countsById[group.id]?.memberCount ?? 0,
              doneCount: countsById[group.id]?.doneCount ?? 0,
            ),
        ];
        // A badge is kept only when a real number can judge it: the streak, a
        // group's khatmah progress, and the lifetime pages. The bid badge has
        // no lifetime source, so it is dropped rather than guessed.
        final badges = <_Badge>[
          (
            icon: LucideIcons.flame,
            title: l10n.badgeStreakWeekTitle,
            sub: l10n.badgeStreakWeekSub,
            on: streak != null && streak >= 7,
            gold: false,
          ),
          (
            icon: LucideIcons.book,
            title: l10n.badgeKhatmahSoonTitle,
            sub: l10n.badgeKhatmahSoonSub,
            on: mappedGroups.any((g) => g.khatmahPercent >= 0.9),
            gold: true,
          ),
          (
            icon: LucideIcons.target,
            title: l10n.badge500Title,
            sub: pagesRead >= 500
                ? null
                : l10n.statsSubBaqyLkSfha(500 - pagesRead),
            on: pagesRead >= 500,
            gold: false,
          ),
        ];

        rows
          ..add(
            _Hero(
              pages: pagesRead,
              pct: pct,
              remaining: remaining,
              streak: streak,
              ink: ink,
              pri: pri,
            ),
          )
          ..add(const SizedBox(height: 10))
          ..add(
            _KpiGrid(
              totalPoints: myTotals.points,
              freezes: myFreeze.activeFreezes,
              consistency: consistency,
              cardColor: card,
              lineColor: line,
              mutedColor: muted,
              inkColor: ink,
            ),
          )
          // «تفصيل نقاط اليوم»: the read the screen already makes carries the
          // parts of every day, and its last row is today — so the breakdown
          // costs no request of its own.
          ..add(
            PointsBreakdownCard(breakdown: uiPointsBreakdown(statList.last)),
          )
          ..add(const SizedBox(height: 12))
          ..add(
            _PeriodSeg(
              period: _period,
              softColor: soft,
              cardColor: card,
              priColor: pri,
              mutedColor: muted,
              onChanged: (p) => setState(() => _period = p),
            ),
          )
          ..add(
            _Panel(
              cardColor: card,
              lineColor: line,
              icon: LucideIcons.calendar,
              title: l10n.pagesTitle,
              trailing: l10n.statsPagesTrailing(total, series.unit, avg),
              priColor: pri,
              mutedColor: muted,
              child: _Bars(
                values: series.values,
                labels: series.labels,
                maxValue: maxValue,
                softColor: soft,
                priColor: pri,
                mutedColor: muted,
                inkColor: ink,
              ),
            ),
          )
          ..add(
            _Panel(
              cardColor: card,
              lineColor: line,
              icon: LucideIcons.flame,
              title: l10n.daysConsistency,
              trailing: streak == null
                  ? '—'
                  : l10n.statsTrailingSlsltkYwma(streak),
              priColor: pri,
              mutedColor: muted,
              child: _Heatmap(
                levels: heatLevels,
                softColor: soft,
                priColor: pri,
                isDark: isDark,
                mutedColor: muted,
              ),
            ),
          );
        if (mappedGroups.isNotEmpty) {
          rows.add(
            _Panel(
              cardColor: card,
              lineColor: line,
              icon: LucideIcons.users,
              title: l10n.myGroupsKhatmahTitle,
              trailing: l10n.statsTrailingMjmwaat(mappedGroups.length),
              priColor: pri,
              mutedColor: muted,
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < mappedGroups.length; i++)
                    _GroupRow(
                      group: mappedGroups[i],
                      metaValue: _groupMeta(
                        l10n,
                        countsById[mappedGroups[i].id],
                      ),
                      isLast: i == mappedGroups.length - 1,
                      lineColor: line,
                      softColor: soft,
                      priColor: pri,
                      mutedColor: muted,
                      inkColor: ink,
                      onTap: widget.onGroupTap == null
                          ? null
                          : () => widget.onGroupTap!(mappedGroups[i]),
                    ),
                ],
              ),
            ),
          );
        }
        rows.add(
          _Panel(
            cardColor: card,
            lineColor: line,
            icon: LucideIcons.award,
            title: l10n.badges,
            trailing: l10n.achievementsSoFar,
            priColor: pri,
            mutedColor: muted,
            child: _BadgesGrid(
              badges: badges,
              softColor: soft,
              cardColor: card,
              priColor: pri,
              mutedColor: muted,
              inkColor: ink,
            ),
          ),
        );
      }
    }

    return KhatwaBackScope(
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
            children: rows,
          ),
        ),
      ),
    );
  }
}

/// Empty state (the HTML `.stats-empty` card): shown when every real number is
/// zero, so the screen says there is nothing yet instead of a wall of zeros.
class _StatsEmpty extends StatelessWidget {
  const _StatsEmpty({
    required this.cardColor,
    required this.lineColor,
    required this.priColor,
    required this.mutedColor,
    required this.inkColor,
    required this.onCreateGroup,
    required this.onDiscoverGroups,
  });

  final Color cardColor;
  final Color lineColor;
  final Color priColor;
  final Color mutedColor;
  final Color inkColor;
  final VoidCallback? onCreateGroup;
  final VoidCallback? onDiscoverGroups;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(18, 30, 18, 24),
      decoration: BoxDecoration(
        color: cardColor,
        border: Border.all(color: lineColor),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: <Widget>[
          Icon(LucideIcons.trendingUp, size: 40, color: priColor),
          const SizedBox(height: 10),
          Text(
            l10n.noDataYet,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              color: inkColor,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            l10n.noStatsDetail,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.9,
              color: mutedColor,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 16),
          // HTML .stats-empty buttons: .btn primary wide (emerald,
          // NOT gold) + .btn ghost wide (card bg, line border, ink
          // text). Built locally and flat (elevation 0): the shared
          // KhatwaGoldButton is gold, and the shared
          // KhatwaOutlineButton is emerald-bordered with emerald
          // text, neither of which matches the HTML here.
          SizedBox(
            height: 52,
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onCreateGroup,
              icon: const Icon(LucideIcons.users, size: 20),
              label: Text(l10n.createGroup),
              style: ElevatedButton.styleFrom(
                backgroundColor: priColor,
                foregroundColor: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF07332B)
                    : Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 9),
          SizedBox(
            height: 52,
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onDiscoverGroups,
              icon: Icon(LucideIcons.globe, size: 20, color: inkColor),
              label: Text(
                l10n.discoverGroups,
                style: TextStyle(color: inkColor, fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: cardColor,
                side: BorderSide(color: lineColor),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Count-up number (HTML `animateCounts`, .6s). [suffix] is part
/// of the same Text so RTL bidi keeps it after the number.
class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.style, this.suffix});

  final int value;
  final TextStyle style;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: 0, end: value),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOut,
      builder: (context, v, child) {
        return Text('$v${suffix ?? ''}', style: style);
      },
    );
  }
}

/// Emerald hero (HTML `.stats-hero`): gradient, decorative ring,
/// count-up pages, flame chip, animated gold bar.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.pages,
    required this.pct,
    required this.remaining,
    required this.streak,
    required this.ink,
    required this.pri,
  });

  final int pages;
  final int pct;
  final int remaining;

  /// The caller's personal streak in the shown group, or null when there is no
  /// group — the chip then reads «—» rather than a fabricated 0.
  final int? streak;
  final Color ink;
  final Color pri;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          // HTML .stats-hero: linear-gradient(160deg, var(--hero),
          // #0a3a33) — same 160deg alignment as the Mushaf hero,
          // NOT the topLeft→bottomRight diagonal.
          begin: Alignment(-0.342, -0.94),
          end: Alignment(0.342, 0.94),
          colors: <Color>[Color(0xFF0E4F45), Color(0xFF0A3A33)],
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      // Clips the decorative arc to the card's rounded rect (like
      // HTML overflow:hidden): the arc's band ends sit outside the
      // card and are cut here, so the arc reads as connected to the
      // top and left edges.
      clipBehavior: Clip.antiAlias,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          // Decorative arc — HTML `.stats-hero::after`, drawn as
          // an arc ONLY (see HeroArc): a 140px circle at top:-42px,
          // inset-inline-end:-42px (the LEFT edge in RTL), border
          // 24px rgba(255,255,255,.06). The arc enters through the
          // top edge and exits through the left edge; nothing is
          // drawn outside the card, in light or dark mode — no full
          // circle, no clipping.
          const HeroArc(
            diameter: 140,
            top: -42,
            left: -42,
            strokeWidth: 24,
            padTop: 18,
            padLeft: 18,
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.pagesReadAcrossGroups,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFFCFE8DD),
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: <Widget>[
                            _CountUp(
                              value: pages,
                              style: const TextStyle(
                                fontSize: 42,
                                fontWeight: FontWeight.w800,
                                height: 1.15,
                                color: Colors.white,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              l10n.page,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFCFE8DD),
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          l10n.statsTaadlMnAlmshfKamla(pct),
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.8,
                            color: Color(0xFFCFE8DD),
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      // SOLID (pre-composited over the hero gradient
                      // at this spot): the decorative arc band passes
                      // behind this chip, so a translucent fill/border
                      // would let the arc show through and wash the
                      // chip out where the band crosses it. solidOver()
                      // gives exactly the colour the translucent chip
                      // had over the plain gradient.
                      color: solidOver(
                        Colors.white.withValues(alpha: 0.14),
                        const Color(0xFF0E4F45),
                      ),
                      border: Border.all(
                        color: solidOver(
                          Colors.white.withValues(alpha: 0.16),
                          const Color(0xFF0E4F45),
                        ),
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          LucideIcons.flame,
                          size: 16,
                          color: Color(0xFFE7C26E),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          streak == null ? '—' : l10n.streakDays(streak!),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: SizedBox(
                  height: 7,
                  child: Stack(
                    children: <Widget>[
                      Container(color: Colors.white.withValues(alpha: 0.2)),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: pct / 100),
                        duration: const Duration(milliseconds: 600),
                        curve: const Cubic(0.2, 0.85, 0.25, 1),
                        builder: (context, t, child) {
                          return FractionallySizedBox(
                            widthFactor: t,
                            alignment: AlignmentDirectional.centerStart,
                            child: Container(color: const Color(0xFFE7C26E)),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                l10n.statsSfhaAlaAtmamKhtma(remaining),
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.8,
                  color: Color(0xFFCFE8DD),
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// KPI grid (HTML `.kpi-grid`): 3 flat cards. The first card is
/// the user's TOTAL points ([totalPoints]), not today's points.
class _KpiGrid extends StatelessWidget {
  const _KpiGrid({
    required this.totalPoints,
    required this.freezes,
    required this.consistency,
    required this.cardColor,
    required this.lineColor,
    required this.mutedColor,
    required this.inkColor,
  });

  final int totalPoints;
  final int freezes;

  /// Completed days over assigned days in the 28-day window, or null when no
  /// day had an assignment — the cell then reads «—».
  final int? consistency;
  final Color cardColor;
  final Color lineColor;
  final Color mutedColor;
  final Color inkColor;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kpis = <({IconData icon, int? value, String label, bool isPct})>[
      (
        icon: LucideIcons.star,
        value: totalPoints,
        label: l10n.totalPointsLabel,
        isPct: false,
      ),
      (
        icon: LucideIcons.snowflake,
        value: freezes,
        label: l10n.freezeAvailableLabel,
        isPct: false,
      ),
      (
        icon: LucideIcons.target,
        value: consistency,
        label: l10n.consistencyPercentLabel,
        isPct: true,
      ),
    ];
    return Row(
      children: <Widget>[
        for (int i = 0; i < kpis.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 9),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              decoration: BoxDecoration(
                color: cardColor,
                border: Border.all(color: lineColor),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: <Widget>[
                  Icon(kpis[i].icon, size: 19, color: KhatwaColors.gold),
                  const SizedBox(height: 2),
                  if (kpis[i].value == null)
                    Text(
                      '—',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: inkColor,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    )
                  else
                    _CountUp(
                      value: kpis[i].value!,
                      suffix: kpis[i].isPct ? '%' : null,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: inkColor,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  Text(
                    kpis[i].label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: mutedColor,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Period mini-segment (HTML `.mini-seg`): soft pill, selected
/// button is a card with the HTML's soft shadow.
class _PeriodSeg extends StatelessWidget {
  const _PeriodSeg({
    required this.period,
    required this.softColor,
    required this.cardColor,
    required this.priColor,
    required this.mutedColor,
    required this.onChanged,
  });

  final _Period period;
  final Color softColor;
  final Color cardColor;
  final Color priColor;
  final Color mutedColor;
  final ValueChanged<_Period> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final options = <(_Period, String)>[
      (_Period.week, l10n.periodWeek),
      (_Period.month, l10n.periodMonth),
      (_Period.all, l10n.all),
    ];
    return SegTabs(
      labels: <String>[for (final option in options) option.$2],
      index: options.indexWhere((option) => option.$1 == period),
      onChanged: (i) => onChanged(options[i].$1),
      trackColor: softColor,
      trackRadius: 999,
      thumbColor: cardColor,
      thumbRadius: 999,
      // The selected pill keeps the HTML's soft drop shadow; its blur
      // spills past the 4px track padding, so the control never clips.
      thumbShadow: <BoxShadow>[
        BoxShadow(
          color: isDark
              ? Colors.black.withValues(alpha: 0.25)
              : const Color(0xFF12211F).withValues(alpha: 0.10),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
      selectedColor: priColor,
      unselectedColor: mutedColor,
      labelStyle: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        fontFamily: AppTheme.fontFamily,
      ),
      pressScale: 0.97,
    );
  }
}

/// Panel (HTML `.panel`): flat card, 1px border, no shadow.
class _Panel extends StatelessWidget {
  const _Panel({
    required this.cardColor,
    required this.lineColor,
    required this.icon,
    required this.title,
    required this.trailing,
    required this.priColor,
    required this.mutedColor,
    required this.child,
  });

  final Color cardColor;
  final Color lineColor;
  final IconData icon;
  final String title;
  final String trailing;
  final Color priColor;
  final Color mutedColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        border: Border.all(color: lineColor),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Icon(icon, size: 18, color: priColor),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).textTheme.bodyLarge?.color,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              Text(
                trailing,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 11.5,
                  color: mutedColor,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Bar chart (HTML `.bars`): value above, 112px track, gold for
/// today; heights animate (.55s).
class _Bars extends StatelessWidget {
  const _Bars({
    required this.values,
    required this.labels,
    required this.maxValue,
    required this.softColor,
    required this.priColor,
    required this.mutedColor,
    required this.inkColor,
  });

  final List<int> values;
  final List<String> labels;
  final int maxValue;
  final Color softColor;
  final Color priColor;
  final Color mutedColor;
  final Color inkColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        for (int i = 0; i < values.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3.5),
              child: Column(
                children: <Widget>[
                  Text(
                    '${values[i]}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: inkColor,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 112,
                    width: 34,
                    decoration: BoxDecoration(
                      color: softColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.bottomCenter,
                    clipBehavior: Clip.antiAlias,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 550),
                      curve: const Cubic(0.2, 0.85, 0.25, 1),
                      height: values[i] == 0
                          ? 0
                          : math.max(6, 112.0 * values[i] / maxValue),
                      width: 34,
                      decoration: BoxDecoration(
                        color: i == values.length - 1
                            ? KhatwaColors.gold
                            : priColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: i == values.length - 1
                          ? FontWeight.w800
                          : FontWeight.w400,
                      color: i == values.length - 1
                          ? (isDark
                                ? KhatwaColors.goldTextDark
                                : KhatwaColors.goldText)
                          : mutedColor,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 28-day heatmap (HTML `.heat`): 7 columns, levels 0..3 + 4
/// freeze; dark variants from the HTML.
class _Heatmap extends StatelessWidget {
  const _Heatmap({
    required this.levels,
    required this.softColor,
    required this.priColor,
    required this.isDark,
    required this.mutedColor,
  });

  final List<int> levels;
  final Color softColor;
  final Color priColor;
  final bool isDark;
  final Color mutedColor;

  Color _colorFor(int level) {
    switch (level) {
      case 1:
        return isDark ? const Color(0xFF1D4034) : const Color(0xFFBFE0D2);
      case 2:
        return isDark ? const Color(0xFF2E7D63) : const Color(0xFF5FAE8F);
      case 3:
        return priColor;
      case 4:
        return isDark ? const Color(0xFF24506E) : const Color(0xFFA9CFE8);
      default:
        return softColor;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 28,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
          ),
          itemBuilder: (context, index) {
            return Container(
              decoration: BoxDecoration(
                color: _colorFor(levels[index]),
                borderRadius: BorderRadius.circular(7),
              ),
            );
          },
        ),
        const SizedBox(height: 11),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: <Widget>[
            _LegendDot(
              color: priColor,
              label: l10n.finishedWirdLegend,
              mutedColor: mutedColor,
            ),
            _LegendDot(
              color: isDark ? const Color(0xFF24506E) : const Color(0xFFA9CFE8),
              label: l10n.freezeDayLegend,
              mutedColor: mutedColor,
            ),
            _LegendDot(
              color: softColor,
              label: l10n.beforeStartLegend,
              mutedColor: mutedColor,
            ),
          ],
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.label,
    required this.mutedColor,
  });

  final Color color;
  final String label;
  final Color mutedColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3.5),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: mutedColor,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
    );
  }
}

/// One group progress row (HTML `.gstat-row`): 38px icon tile,
/// name, meta, khatmah bar + %.
class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.group,
    required this.metaValue,
    required this.isLast,
    required this.lineColor,
    required this.softColor,
    required this.priColor,
    required this.mutedColor,
    required this.inkColor,
    required this.onTap,
  });

  final UiGroup group;

  /// The meta line's tail: how many of the group finished today («٥/٨ أنهوا»),
  /// or «—» when that count is not known.
  final String metaValue;
  final bool isLast;
  final Color lineColor;
  final Color softColor;
  final Color priColor;
  final Color mutedColor;
  final Color inkColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final Widget row = Row(
      children: <Widget>[
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: group.color,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(_iconFor(group.iconName), size: 19, color: Colors.white),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: inkColor,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                l10n.statsSfhatYwmyaSlslaYwma(
                  group.pagesPerDay,
                  group.streak ?? 0,
                  metaValue,
                ),
                style: TextStyle(
                  fontSize: 11.5,
                  color: mutedColor,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: SizedBox(
                  height: 5,
                  child: Stack(
                    children: <Widget>[
                      Container(color: softColor),
                      FractionallySizedBox(
                        widthFactor: group.khatmahPercent,
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(color: priColor),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 11),
        Text(
          '${(group.khatmahPercent * 100).round()}%',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: priColor,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
    );
    return Container(
      // HTML .gstat-row: padding 12px 0 (12 top AND bottom),
      // last row padding-bottom 2 and no border.
      padding: EdgeInsets.fromLTRB(0, 12, 0, isLast ? 2 : 12),
      decoration: BoxDecoration(
        border: isLast ? null : Border(bottom: BorderSide(color: lineColor)),
      ),
      child: onTap == null
          ? row
          : KhatwaPressScale(
              pressedScale: 0.985,
              child: Material(
                color: Colors.transparent,
                child: InkWell(onTap: onTap, child: row),
              ),
            ),
    );
  }

  static IconData _iconFor(String name) {
    switch (name) {
      case 'sunrise':
        return LucideIcons.sunrise;
      case 'house':
        return LucideIcons.house;
      default:
        return LucideIcons.users;
    }
  }
}

/// One badge card: its glyph, its title, an optional subtitle, and the two
/// switches the design draws (earned / gold).
typedef _Badge = ({
  IconData icon,
  String title,
  String? sub,
  bool on,
  bool gold,
});

/// Badges grid (HTML `.badges`): 2 columns; gold cards for earned special
/// badges; locked cards at 55% opacity. The list may be odd — a badge whose
/// threshold real data cannot judge is dropped rather than guessed — so the
/// last row may hold a single card.
class _BadgesGrid extends StatelessWidget {
  const _BadgesGrid({
    required this.badges,
    required this.softColor,
    required this.cardColor,
    required this.priColor,
    required this.mutedColor,
    required this.inkColor,
  });

  final List<_Badge> badges;
  final Color softColor;
  final Color cardColor;
  final Color priColor;
  final Color mutedColor;
  final Color inkColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // HTML .badge-card.gold: gold-soft bg in light; in dark the
    // palette rule switches it to a soft bg.
    final goldSoft = isDark ? softColor : KhatwaColors.goldSoft;
    final goldText = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
    // HTML `.badges` is a CSS grid with auto-height rows: each card sizes to
    // its content (a 2-line subtitle must fit). A fixed childAspectRatio
    // overflowed, so IntrinsicHeight rows pair the cards instead.
    final rows = <Widget>[];
    for (var i = 0; i < badges.length; i += 2) {
      final left = badges[i];
      final right = i + 1 < badges.length ? badges[i + 1] : null;
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + 2 < badges.length ? 9 : 0),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _BadgeCard(
                    badge: left,
                    softColor: softColor,
                    cardColor: cardColor,
                    priColor: priColor,
                    mutedColor: mutedColor,
                    inkColor: inkColor,
                    goldSoft: goldSoft,
                    goldText: goldText,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: right == null
                      ? const SizedBox.shrink()
                      : _BadgeCard(
                          badge: right,
                          softColor: softColor,
                          cardColor: cardColor,
                          priColor: priColor,
                          mutedColor: mutedColor,
                          inkColor: inkColor,
                          goldSoft: goldSoft,
                          goldText: goldText,
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Column(children: rows);
  }
}

/// One badge card (HTML `.badge-card`).
class _BadgeCard extends StatelessWidget {
  const _BadgeCard({
    required this.badge,
    required this.softColor,
    required this.cardColor,
    required this.priColor,
    required this.mutedColor,
    required this.inkColor,
    required this.goldSoft,
    required this.goldText,
  });

  final _Badge badge;
  final Color softColor;
  final Color cardColor;
  final Color priColor;
  final Color mutedColor;
  final Color inkColor;
  final Color goldSoft;
  final Color goldText;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: badge.on ? 1 : 0.55,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: badge.gold ? goldSoft : softColor,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                // HTML .badge-card .bic: card bg in light, soft bg
                // in dark.
                color: Theme.of(context).brightness == Brightness.dark
                    ? softColor
                    : cardColor,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                badge.icon,
                size: 18,
                color: badge.gold ? goldText : priColor,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    badge.title,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      fontWeight: FontWeight.w700,
                      color: inkColor,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  if (badge.sub != null)
                    Text(
                      badge.sub!,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.65,
                        color: mutedColor,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sub-screen header (HTML `.subhead`): 44px circle back button,
/// 19px bold title, 12px muted subtitle.
class _Subhead extends StatelessWidget {
  const _Subhead({
    required this.title,
    required this.subtitle,
    required this.onBack,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 44,
            height: 44,
            child: Material(
              color: card,
              shape: CircleBorder(side: BorderSide(color: line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onBack,
                child: Icon(LucideIcons.chevronRight, size: 22, color: ink),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Loading state: a single centred spinner while the reads are in flight, so
/// the screen never flashes a wall of zeros before the numbers land.
class _StatsLoading extends StatelessWidget {
  const _StatsLoading({required this.priColor});

  final Color priColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 90),
      child: Center(
        child: KhatwaSpinner(color: priColor, size: 28, strokeWidth: 3),
      ),
    );
  }
}

/// Error state: one clean Arabic sentence and a retry that re-reads every
/// provider. No stack trace, no host and no HTTP detail ever reaches the user.
class _StatsError extends StatelessWidget {
  const _StatsError({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
    required this.cardColor,
    required this.lineColor,
    required this.inkColor,
    required this.mutedColor,
    required this.priColor,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;
  final Color cardColor;
  final Color lineColor;
  final Color inkColor;
  final Color mutedColor;
  final Color priColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(18, 30, 18, 24),
      decoration: BoxDecoration(
        color: cardColor,
        border: Border.all(color: lineColor),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: <Widget>[
          Icon(LucideIcons.circleAlert, size: 40, color: priColor),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.9,
              color: mutedColor,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 52,
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onRetry,
              icon: Icon(LucideIcons.refreshCw, size: 20, color: inkColor),
              label: Text(
                retryLabel,
                style: TextStyle(color: inkColor, fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                backgroundColor: cardColor,
                side: BorderSide(color: lineColor),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
