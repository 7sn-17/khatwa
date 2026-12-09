import 'dart:math' as math;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/placeholder/placeholder_data.dart';
import 'package:khatwa/ui/widgets/hero_arc.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// DEMO DATA ONLY — copied from the HTML prototype's seedDummy()
/// and renderStats(). TODO(provider): wire to the repo's providers
/// (completions, streaks, points, groups); never ship as real data.
const int _demoPagesRead = 486;
const int _demoStreak = 24;

// Total points are NOT a const here: the KPI shows the user's
// TOTAL (lifetime) points, from the placeholder member data
// ([PlaceholderData.currentUserTotalPoints], demo 2460 for the
// signed-in user) — NOT today's 120. TODO(provider): replace
// with the real lifetime-total points provider.

/// Freeze available: personal 0 + groups' freeze (2 + 0 + 0).
const int _demoFreezesAvailable = 2;

/// Consistency: (ok/freeze week cells + done today) / (cells +
/// groups) = (17 + 1) / (18 + 3) = 86%.
const int _demoConsistency = 86;

enum _Period { week, month, all }

/// Statistics — faithful rebuild of the HTML prototype's
/// `#view-stats` (`renderStats`).
///
/// Layout (HTML v17): subhead (back + "إحصائياتي" + "ثباتك
/// وصفحاتك عبر مجموعاتك"); emerald hero (gradient, decorative
/// ring, 42px count-up pages, "تعادل 80% من المصحف كاملاً",
/// flame chip "سلسلة 24 يوماً", gold bar 80%, "118 صفحة على
/// إتمام ختمة كاملة بإذن الله"); KPI grid (2460 النقاط الكلية / 2
/// تجميد متاح / 86% نسبة الثبات); period mini-segment
/// (الأسبوع/الشهر/الكل) that re-computes the chart; panel
/// "صفحاتك" with animated bars (week [11,12,14,12,15,13,7],
/// today in gold); panel "ثبات آخر 28 يوماً" with the 28-cell
/// heatmap (l1/l2/l3/freeze levels, legend); panel "مجموعاتك
/// وختماتها" with per-group rows (icon tile, pages/day, streak,
/// khatmah bar + %); panel "شاراتك" with the 2×2 badge grid
/// (week streak on, finished bid gold on, near-khatmah gold on,
/// 500 pages locked — "باقي لك 14 صفحة").
///
/// With no groups, the HTML shows only the hero plus an empty
/// panel ("لا إحصائيات بعد" + create/discover buttons) instead
/// of the panels below.
///
/// Flat like the HTML: panels have a 1px border and no shadow;
/// only the selected period pill has the HTML's soft shadow.
/// Tapping a group row opens that group (via [onGroupTap]).
class StatisticsScreen extends StatefulWidget {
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
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  _Period _period = _Period.week;

  /// Series exactly as HTML `statsSeries()`: week base 13 pages
  /// (5+5+3 across groups), today 7 (group 2 finished 5 + bid 2);
  /// month base*7; all personalPages fractions.
  ({List<String> labels, List<int> values, int days, String unit}) _series() {
    switch (_period) {
      case _Period.month:
        return (
          labels: const <String>[
            'قبل 3 أسابيع',
            'قبل أسبوعين',
            'الأسبوع الماضي',
            'هذا الأسبوع',
          ],
          values: const <int>[71, 82, 93, 91],
          days: 28,
          unit: 'صفحة في 4 أسابيع',
        );
      case _Period.all:
        return (
          labels: const <String>[
            'قبل 5 أشهر',
            'قبل 4 أشهر',
            'قبل 3 أشهر',
            'قبل شهرين',
            'الشهر الماضي',
            'هذا الشهر',
          ],
          values: const <int>[39, 58, 73, 87, 107, 122],
          days: _demoStreak,
          unit: 'صفحة منذ بدايتك',
        );
      case _Period.week:
        return (
          labels: const <String>[
            'الأحد',
            'الإثنين',
            'الثلاثاء',
            'الأربعاء',
            'الخميس',
            'الجمعة',
            'اليوم',
          ],
          values: const <int>[11, 12, 14, 12, 15, 13, 7],
          days: 7,
          unit: 'صفحة هذا الأسبوع',
        );
    }
  }

  /// Heat cells exactly as HTML `renderStats()`: for i in 0..27,
  /// age = 27-i; age < 24 → i%11==5 is a freeze day, else level
  /// 1 + (i*7)%3; older cells are empty (before joining).
  /// 0 = empty, 1..3 = levels, 4 = freeze day.
  List<int> _heatLevels() {
    return <int>[
      for (int i = 0; i < 28; i++)
        if (27 - i >= _demoStreak)
          0
        else if (i % 11 == 5)
          4
        else
          1 + (i * 7) % 3,
    ];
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
    final pct = (_demoPagesRead % 604 * 100 / 604).round();
    const remaining = 604 - (_demoPagesRead % 604);
    final series = _series();
    final total = series.values.fold<int>(0, (a, v) => a + v);
    final maxValue = series.values.fold<int>(1, (m, v) => v > m ? v : m);
    // HTML: Math.round(avg*10)/10 — a whole result prints without
    // the decimal ("12", not "12.0").
    final avgRounded = ((total / series.days) * 10).round() / 10;
    final avg = avgRounded == avgRounded.truncateToDouble()
        ? '${avgRounded.truncate()}'
        : '$avgRounded';

    return KhatwaBackScope(
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
            children: <Widget>[
              _Subhead(
                title: l10n.myStatistics,
                subtitle: l10n.myStatisticsSub,
                onBack: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(height: 10),
              _Hero(pct: pct, remaining: remaining, ink: ink, pri: pri),
              if (PlaceholderData.groups.isEmpty)
                _StatsEmpty(
                  cardColor: card,
                  lineColor: line,
                  priColor: pri,
                  mutedColor: muted,
                  inkColor: ink,
                  onCreateGroup: widget.onCreateGroup,
                  onDiscoverGroups: widget.onDiscoverGroups,
                )
              else ...<Widget>[
                const SizedBox(height: 10),
                _KpiGrid(
                  totalPoints: PlaceholderData.currentUserTotalPoints,
                  cardColor: card,
                  lineColor: line,
                  mutedColor: muted,
                  inkColor: ink,
                ),
                const SizedBox(height: 12),
                _PeriodSeg(
                  period: _period,
                  softColor: soft,
                  cardColor: card,
                  priColor: pri,
                  mutedColor: muted,
                  onChanged: (p) => setState(() => _period = p),
                ),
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
                _Panel(
                  cardColor: card,
                  lineColor: line,
                  icon: LucideIcons.flame,
                  title: l10n.daysConsistency,
                  trailing: l10n.statsTrailingSlsltkYwma(_demoStreak),
                  priColor: pri,
                  mutedColor: muted,
                  child: _Heatmap(
                    levels: _heatLevels(),
                    softColor: soft,
                    priColor: pri,
                    isDark: isDark,
                    mutedColor: muted,
                  ),
                ),
                _Panel(
                  cardColor: card,
                  lineColor: line,
                  icon: LucideIcons.users,
                  title: l10n.myGroupsKhatmahTitle,
                  trailing: l10n.statsTrailingMjmwaat(
                    PlaceholderData.groups.length,
                  ),
                  priColor: pri,
                  mutedColor: muted,
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < PlaceholderData.groups.length; i++)
                        _GroupRow(
                          group: PlaceholderData.groups[i],
                          done: PlaceholderData.today(
                            group: PlaceholderData.groups[i],
                          ).finished,
                          isLast: i == PlaceholderData.groups.length - 1,
                          lineColor: line,
                          softColor: soft,
                          priColor: pri,
                          mutedColor: muted,
                          inkColor: ink,
                          onTap: widget.onGroupTap == null
                              ? null
                              : () => widget.onGroupTap!(
                                  PlaceholderData.groups[i],
                                ),
                        ),
                    ],
                  ),
                ),
                _Panel(
                  cardColor: card,
                  lineColor: line,
                  icon: LucideIcons.award,
                  title: l10n.badges,
                  trailing: l10n.achievementsSoFar,
                  priColor: pri,
                  mutedColor: muted,
                  child: _BadgesGrid(
                    softColor: soft,
                    cardColor: card,
                    priColor: pri,
                    mutedColor: muted,
                    inkColor: ink,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Empty state (HTML `.stats-empty`): shown instead of every
/// panel below the hero when the user is in no group yet.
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
            l10n.noStatsYet,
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
    required this.pct,
    required this.remaining,
    required this.ink,
    required this.pri,
  });

  final int pct;
  final int remaining;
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
                            const _CountUp(
                              value: _demoPagesRead,
                              style: TextStyle(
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
                          l10n.streakDays(_demoStreak),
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
    required this.cardColor,
    required this.lineColor,
    required this.mutedColor,
    required this.inkColor,
  });

  final int totalPoints;
  final Color cardColor;
  final Color lineColor;
  final Color mutedColor;
  final Color inkColor;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kpis = <({IconData icon, int value, String label, bool isPct})>[
      (
        icon: LucideIcons.star,
        value: totalPoints,
        label: l10n.totalPointsLabel,
        isPct: false,
      ),
      (
        icon: LucideIcons.snowflake,
        value: _demoFreezesAvailable,
        label: l10n.freezeAvailableLabel,
        isPct: false,
      ),
      (
        icon: LucideIcons.target,
        value: _demoConsistency,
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
                  _CountUp(
                    value: kpis[i].value,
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
    final options = <(_Period, String)>[
      (_Period.week, l10n.periodWeek),
      (_Period.month, l10n.periodMonth),
      (_Period.all, l10n.all),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: softColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: <Widget>[
          for (final option in options)
            Expanded(
              child: _PeriodButton(
                label: option.$2,
                selected: period == option.$1,
                cardColor: cardColor,
                priColor: priColor,
                mutedColor: mutedColor,
                onTap: () => onChanged(option.$1),
              ),
            ),
        ],
      ),
    );
  }
}

class _PeriodButton extends StatelessWidget {
  const _PeriodButton({
    required this.label,
    required this.selected,
    required this.cardColor,
    required this.priColor,
    required this.mutedColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color cardColor;
  final Color priColor;
  final Color mutedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return KhatwaPressScale(
      child: Material(
        // Transparent: the background colour lives in the same
        // BoxDecoration as the shadow below. (Bug fixed: the white
        // used to be on this Material while the shadow was on the
        // transparent inner Container, so the shadow painted OVER
        // the white and the selected pill rendered grey
        // #E7E8E8 instead of white. HTML puts background + shadow
        // on the same button, so the pill stays pure white and the
        // shadow only shows outside it.)
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 42),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? cardColor : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              boxShadow: selected
                  ? <BoxShadow>[
                      BoxShadow(
                        // HTML dark shadow is rgba(0,0,0,.25); the
                        // light ink shadow is invisible on dark.
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.black.withValues(alpha: 0.25)
                            : const Color(0xFF12211F).withValues(alpha: 0.10),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: selected ? priColor : mutedColor,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ),
      ),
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
    required this.done,
    required this.isLast,
    required this.lineColor,
    required this.softColor,
    required this.priColor,
    required this.mutedColor,
    required this.inkColor,
    required this.onTap,
  });

  final UiGroup group;
  final bool done;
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
                  group.streak,
                  done ? l10n.finishedTodayMeta : l10n.waitingTodayMeta,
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

/// Badges grid (HTML `.badges`): 2 columns; gold cards for
/// earned special badges; locked cards at 55% opacity.
class _BadgesGrid extends StatelessWidget {
  const _BadgesGrid({
    required this.softColor,
    required this.cardColor,
    required this.priColor,
    required this.mutedColor,
    required this.inkColor,
  });

  final Color softColor;
  final Color cardColor;
  final Color priColor;
  final Color mutedColor;
  final Color inkColor;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // HTML .badge-card.gold: gold-soft bg in light; in dark the
    // palette rule switches it to a soft bg.
    final goldSoft = isDark ? softColor : KhatwaColors.goldSoft;
    final goldText = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
    final badges =
        <({IconData icon, String title, String sub, bool on, bool gold})>[
          (
            icon: LucideIcons.flame,
            title: l10n.badgeStreakWeekTitle,
            sub: l10n.badgeStreakWeekSub,
            on: true,
            gold: false,
          ),
          (
            icon: LucideIcons.gavel,
            title: l10n.badgeBidTitle,
            sub: l10n.badgeBidSub,
            on: true,
            gold: true,
          ),
          (
            icon: LucideIcons.book,
            title: l10n.badgeKhatmahSoonTitle,
            sub: l10n.badgeKhatmahSoonSub,
            on: true,
            gold: true,
          ),
          (
            icon: LucideIcons.target,
            title: l10n.badge500Title,
            sub: l10n.statsSubBaqyLkSfha(500 - _demoPagesRead),
            on: false,
            gold: false,
          ),
        ];
    // HTML `.badges` is a CSS grid with auto-height rows: each
    // card sizes to its content (a 2-line subtitle must fit).
    // A fixed childAspectRatio overflowed, so the grid is two
    // IntrinsicHeight rows instead of a fixed-height GridView.
    return Column(
      children: <Widget>[
        for (int r = 0; r < 2; r++)
          Padding(
            padding: EdgeInsets.only(bottom: r == 0 ? 9 : 0),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (int c = 0; c < 2; c++) ...<Widget>[
                    if (c > 0) const SizedBox(width: 9),
                    Expanded(
                      child: _BadgeCard(
                        badge: badges[r * 2 + c],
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
                ],
              ),
            ),
          ),
      ],
    );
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

  final ({IconData icon, String title, String sub, bool on, bool gold}) badge;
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
                  Text(
                    badge.sub,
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
