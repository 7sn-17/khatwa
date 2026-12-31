import 'dart:math' as math;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Which server period «مصدر النقاط» is showing.
enum PointsSourcesPeriod {
  /// The current Asia/Damascus day (`my_points_sources_today`).
  today,

  /// The member's lifetime totals (`my_points_sources`).
  all;

  /// The server argument for the detail RPCs.
  String get wire => name;
}

/// «مصدر النقاط» — every real points source for today or all time.
///
/// [sources] is the server's own itemized breakdown. Zero rows are never
/// drawn, rewards and deductions are tappable for their detail sheets, and the
/// gold total bar sits at the bottom of the card. Nothing here recomputes a
/// total; the server's rows sum to it exactly.
class PointsSourcesCard extends StatelessWidget {
  /// Creates the card.
  const PointsSourcesCard({
    required this.sources,
    this.period = PointsSourcesPeriod.all,
    this.onPeriodChanged,
    this.onRewardsTap,
    this.onDeductionsTap,
    super.key,
  });

  /// The server's itemized totals for [period].
  final PointsSources sources;

  /// The period currently shown.
  final PointsSourcesPeriod period;

  /// Called when the member switches between «يومي» and «الكل».
  final ValueChanged<PointsSourcesPeriod>? onPeriodChanged;

  /// Opens the rewards detail sheet (when rewards are non-zero).
  final VoidCallback? onRewardsTap;

  /// Opens the deductions detail sheet (when deductions are non-zero).
  final VoidCallback? onDeductionsTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final hasBreakdown =
        sources.morning +
            sources.evening +
            sources.sleep +
            sources.afterPrayer +
            sources.waking +
            sources.adhkarOther >
        0;
    // Old server payloads (before the itemized adhkar/rewards columns) fall
    // back to the aggregate columns; the current server always has both.
    final hasCurrentShape =
        hasBreakdown ||
        sources.weekly != 0 ||
        sources.invitations != 0 ||
        sources.adjustments != 0 ||
        sources.losses != 0 ||
        sources.backlog != 0 ||
        sources.legacy != 0;
    final rewardsTotal = hasCurrentShape ? sources.weekly : sources.rewards;
    final adhkarOther = hasBreakdown ? sources.adhkarOther : 0;
    final parts = <_SourcePart>[];
    void add({
      required String key,
      required IconData icon,
      required String label,
      required int value,
      required Color color,
      VoidCallback? onTap,
    }) {
      if (value == 0) return;
      parts.add(
        _SourcePart(
          key: key,
          icon: icon,
          label: label,
          value: value,
          color: color,
          onTap: onTap,
        ),
      );
    }

    add(
      key: 'wird',
      icon: LucideIcons.bookOpen,
      label: l10n.pointsSourceWird,
      value: sources.wird,
      color: t.pri,
    );
    add(
      key: 'extra',
      icon: LucideIcons.bookPlus,
      label: l10n.pointsSourceExtra,
      value: sources.extra,
      color: isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold,
    );
    add(
      key: 'backlog',
      icon: LucideIcons.history,
      label: l10n.pointsSourceBacklog,
      value: sources.backlog,
      color: isDark ? KhatwaColors.freezeBlue : KhatwaColors.info,
    );
    if (hasBreakdown) {
      add(
        key: 'morning',
        icon: LucideIcons.sunrise,
        label: l10n.pointsSourceMorning,
        value: sources.morning,
        color: isDark ? KhatwaColors.freezeBlue : KhatwaColors.info,
      );
      add(
        key: 'evening',
        icon: LucideIcons.sunset,
        label: l10n.pointsSourceEvening,
        value: sources.evening,
        color: isDark ? KhatwaColors.heartDark : KhatwaColors.heart,
      );
      add(
        key: 'sleep',
        icon: LucideIcons.moonStar,
        label: l10n.pointsSourceSleep,
        value: sources.sleep,
        color: isDark ? KhatwaColors.freezeBlue : KhatwaColors.emerald,
      );
      add(
        key: 'after_prayer',
        icon: LucideIcons.sparkles,
        label: l10n.pointsSourceAfterPrayer,
        value: sources.afterPrayer,
        color: isDark ? KhatwaColors.successBright : KhatwaColors.success,
      );
      add(
        key: 'waking',
        icon: LucideIcons.sun,
        label: l10n.pointsSourceWaking,
        value: sources.waking,
        color: isDark ? KhatwaColors.freezeBlue : KhatwaColors.info,
      );
      add(
        key: 'adhkar_other',
        icon: LucideIcons.sparkles,
        label: l10n.pointsSourceAdhkarOther,
        value: adhkarOther,
        color: isDark ? KhatwaColors.successBright : KhatwaColors.success,
      );
    } else {
      add(
        key: 'adhkar',
        icon: LucideIcons.sparkles,
        label: l10n.pointsSourceAdhkar,
        value: sources.adhkar,
        color: isDark ? KhatwaColors.successBright : KhatwaColors.success,
      );
    }
    add(
      key: 'streak',
      icon: LucideIcons.flame,
      label: l10n.pointsSourceStreak,
      value: sources.streak,
      color: isDark ? KhatwaColors.heartDark : KhatwaColors.heart,
    );
    add(
      key: 'rewards',
      icon: LucideIcons.gift,
      label: l10n.pointsSourceRewards,
      value: rewardsTotal,
      color: isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold,
      onTap: onRewardsTap,
    );
    add(
      key: 'invitations',
      icon: LucideIcons.users,
      label: l10n.pointsSourceInvitations,
      value: sources.invitations,
      color: isDark ? KhatwaColors.successBright : KhatwaColors.success,
    );
    add(
      key: 'adjustments',
      icon: LucideIcons.slidersHorizontal,
      label: l10n.pointsSourceAdjustments,
      value: sources.adjustments,
      color: isDark ? KhatwaColors.freezeBlue : KhatwaColors.info,
    );
    add(
      key: 'losses',
      icon: LucideIcons.arrowDown,
      label: l10n.pointsSourceLosses,
      value: sources.losses,
      color: isDark ? KhatwaColors.heartDark : KhatwaColors.danger,
      onTap: onDeductionsTap,
    );
    add(
      key: 'legacy',
      icon: LucideIcons.clock,
      label: l10n.pointsSourceLegacy,
      value: sources.legacy,
      color: isDark ? KhatwaColors.freezeBlue : KhatwaColors.info,
    );

    final positive = parts.where((p) => p.value > 0).toList();
    final donutParts = positive.isEmpty ? parts : positive;
    final emptyMessage = period == PointsSourcesPeriod.today
        ? l10n.pointsEmpty
        : l10n.pointsEmptyAll;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.soft,
                  shape: BoxShape.circle,
                ),
                child: Icon(LucideIcons.pieChart, size: 17, color: t.pri),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.pointsSourcesTitle,
                  style: KhatwaText.rowTitle(t.ink)
                      .copyWith(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PeriodToggle(period: period, onChanged: onPeriodChanged),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: <Widget>[...previous, ?current],
            ),
            transitionBuilder: (child, animation) {
              if (reduce) return child;
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.03),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: KeyedSubtree(
              key: ValueKey<String>('points-content-${period.name}'),
              child: parts.isEmpty
                  ? _EmptySources(message: emptyMessage)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: _SourcesDonut(
                            parts: donutParts,
                            total: sources.total,
                            ink: t.ink,
                            muted: t.muted,
                            soft: t.soft,
                          ),
                        ),
                        const SizedBox(height: 14),
                        for (final part in parts)
                          _SourceRow(
                            part: part,
                            amount: _amountFor(l10n, part.value),
                            muted: t.muted,
                          ),
                        const SizedBox(height: 10),
                        _TotalRow(
                          label: l10n.pointsRowTotal,
                          total: sources.total,
                          isDark: isDark,
                          ink: t.ink,
                          gold: isDark
                              ? KhatwaColors.goldTextDark
                              : KhatwaColors.goldText,
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

String _amountFor(AppLocalizations l10n, int value) {
  if (value < 0) return l10n.pointsLossAmount(value.abs());
  return l10n.pointsAmount(value);
}

class _PeriodToggle extends StatelessWidget {
  const _PeriodToggle({required this.period, required this.onChanged});

  final PointsSourcesPeriod period;
  final ValueChanged<PointsSourcesPeriod>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final labels = <(PointsSourcesPeriod, String)>[
      (PointsSourcesPeriod.today, l10n.pointsPeriodToday),
      (PointsSourcesPeriod.all, l10n.pointsPeriodAll),
    ];
    final active = period == PointsSourcesPeriod.today ? 0 : 1;
    const duration = Duration(milliseconds: 240);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segment = constraints.maxWidth / labels.length;
          return Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              AnimatedPositionedDirectional(
                duration: reduce ? Duration.zero : duration,
                curve: Curves.easeOutCubic,
                start: active * segment,
                top: 0,
                bottom: 0,
                width: segment,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: t.line),
                  ),
                ),
              ),
              Row(
                children: <Widget>[
                  for (final (value, label) in labels)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: value == period,
                        child: GestureDetector(
                          key: ValueKey<String>('points-period-${value.name}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: onChanged == null
                              ? null
                              : () => onChanged!(value),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 36),
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: reduce ? Duration.zero : duration,
                                curve: Curves.easeOutCubic,
                                style:
                                    KhatwaText.rowTitle(
                                      value == period ? t.pri : t.muted,
                                    ).copyWith(
                                      fontSize: 12.5,
                                      fontWeight: value == period
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                    ),
                                child: Text(
                                  label,
                                  textAlign: TextAlign.center,
                                  softWrap: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SourcePart {
  const _SourcePart({
    required this.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.onTap,
  });

  final String key;
  final IconData icon;
  final String label;
  final int value;
  final Color color;
  final VoidCallback? onTap;
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.part,
    required this.amount,
    required this.muted,
  });

  final _SourcePart part;
  final String amount;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: part.color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(part.icon, size: 16, color: part.color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              part.label,
              softWrap: true,
              style: KhatwaText.rowTitle(t.ink),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              amount,
              textAlign: TextAlign.end,
              softWrap: true,
              style: KhatwaText.rowTitle(part.color),
            ),
          ),
          if (part.onTap != null) ...[
            const SizedBox(width: 2),
            Icon(LucideIcons.chevronLeft, size: 16, color: muted),
          ],
        ],
      ),
    );
    if (part.onTap == null) {
      return KeyedSubtree(
        key: ValueKey<String>('points-source-${part.key}'),
        child: content,
      );
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey<String>('points-source-${part.key}'),
        borderRadius: BorderRadius.circular(12),
        onTap: part.onTap,
        child: content,
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.total,
    required this.isDark,
    required this.ink,
    required this.gold,
  });

  final String label;
  final int total;
  final bool isDark;
  final Color ink;
  final Color gold;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final goldStart = isDark
        ? KhatwaColors.goldSoftDark
        : KhatwaColors.goldSoft;
    final goldEnd = isDark
        ? KhatwaColors.goldTextDark.withValues(alpha: 0.12)
        : KhatwaColors.gold.withValues(alpha: 0.10);
    return Container(
      key: const ValueKey<String>('points-total-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
          colors: <Color>[goldStart, goldEnd],
        ),
        border: Border.all(
          color: (isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold)
              .withValues(alpha: 0.28),
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold)
                  .withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(LucideIcons.trophy, size: 15, color: gold),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              softWrap: true,
              style: KhatwaText.rowTitle(ink)
                  .copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 750),
              curve: Curves.easeOutCubic,
              builder: (context, progress, _) {
                final shown = (total * progress).round();
                return Text(
                  _animatedAmount(l10n, shown, total),
                  textAlign: TextAlign.end,
                  softWrap: true,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                    color: gold,
                    fontFamily: AppTheme.fontFamily,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _animatedAmount(AppLocalizations l10n, int shown, int target) {
    if (target < 0) return l10n.pointsLossAmount(shown.abs());
    return l10n.pointsAmount(shown);
  }
}

class _EmptySources extends StatelessWidget {
  const _EmptySources({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: t.soft, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Icon(LucideIcons.pieChart, size: 21, color: t.pri),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            softWrap: true,
            style: KhatwaText.body(t.muted),
          ),
        ],
      ),
    );
  }
}

class _SourcesDonut extends StatelessWidget {
  const _SourcesDonut({
    required this.parts,
    required this.total,
    required this.ink,
    required this.muted,
    required this.soft,
  });

  final List<_SourcePart> parts;
  final int total;
  final Color ink;
  final Color muted;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final positiveTotal = parts.fold<int>(
      0,
      (sum, part) => sum + (part.value > 0 ? part.value : 0),
    );
    final slices = <({double fraction, Color color})>[
      for (final p in parts)
        if (p.value > 0)
          (
            fraction: p.value / (positiveTotal <= 0 ? 1 : positiveTotal),
            color: p.color,
          ),
    ];
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 750),
      curve: Curves.easeOutCubic,
      builder: (context, progress, _) {
        final shown = (total.abs() * progress).round();
        final center = total < 0 ? '−$shown' : '$shown';
        return SizedBox(
          width: 150,
          height: 150,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size.square(150),
                painter: _SourcesDonutPainter(
                  soft: soft,
                  slices: slices,
                  progress: progress,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 26),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        center,
                        style: KhatwaText.rowTitle(ink).copyWith(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        l10n.pointsRowTotal,
                        style: KhatwaText.body(muted).copyWith(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SourcesDonutPainter extends CustomPainter {
  const _SourcesDonutPainter({
    required this.soft,
    required this.slices,
    required this.progress,
  });

  final Color soft;
  final List<({double fraction, Color color})> slices;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const thickness = 15.0;
    final rect = (Offset.zero & size).deflate(thickness / 2 + 1);
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..color = soft,
    );
    if (slices.isEmpty) return;
    const gap = 0.055;
    final sweepSoFar = 2 * math.pi * progress.clamp(0.0, 1.0);
    var cursor = 0.0;
    for (final slice in slices) {
      final sweep = 2 * math.pi * slice.fraction;
      final start = -math.pi / 2 + cursor;
      final visible = (sweepSoFar - cursor).clamp(0.0, sweep);
      if (visible > 0.001) {
        final drawSweep = visible >= sweep
            ? math.max(sweep - gap, sweep * 0.6)
            : math.max(visible - gap / 2, visible * 0.5);
        if (drawSweep > 0.001) {
          canvas.drawArc(
            rect,
            start + gap / 2,
            drawSweep,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = thickness
              ..strokeCap = StrokeCap.round
              ..color = slice.color,
          );
        }
      }
      cursor += sweep;
    }
  }

  @override
  bool shouldRepaint(_SourcesDonutPainter old) {
    if (old.soft != soft ||
        old.progress != progress ||
        old.slices.length != slices.length) {
      return true;
    }
    for (var i = 0; i < slices.length; i++) {
      if (old.slices[i] != slices[i]) return true;
    }
    return false;
  }
}
