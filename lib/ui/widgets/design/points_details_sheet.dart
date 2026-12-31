import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/ranking_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/points_sources_card.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the rewards detail sheet for [period]: achievement and encouragement
/// rewards with their reason, value, and date, summing to the rewards row.
Future<void> showPointsRewardsDetails(
  BuildContext context, {
  required PointsSourcesPeriod period,
}) => showKhatwaSheet<void>(
  context,
  builder: (_) => PointsRewardsDetailsSheet(period: period),
);

/// Opens the deductions detail sheet for [period]: every negative adjustment
/// with its true cause, value, and date, summing to the losses row.
Future<void> showPointsDeductionsDetails(
  BuildContext context, {
  required PointsSourcesPeriod period,
}) => showKhatwaSheet<void>(
  context,
  builder: (_) => PointsDeductionsDetailsSheet(period: period),
);

/// The reward detail sheet body (used directly by widget tests too).
class PointsRewardsDetailsSheet extends ConsumerWidget {
  /// Creates the detail sheet.
  const PointsRewardsDetailsSheet({required this.period, super.key});

  /// Which period to read.
  final PointsSourcesPeriod period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final details = ref.watch(pointsRewardDetailsProvider(period.wire));
    return _SheetFrame(
      icon: LucideIcons.gift,
      title: l10n.pointsRewardsDetailsTitle,
      subtitle: period == PointsSourcesPeriod.today
          ? l10n.pointsRewardsToday
          : l10n.pointsRewardsAll,
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        child: KeyedSubtree(
          key: ValueKey<String>('rewards-${details.isLoading}'),
          child: details.when(
            loading: () => const _SheetLoading(),
            error: (_, _) => _SheetError(
              onRetry: () =>
                  ref.invalidate(pointsRewardDetailsProvider(period.wire)),
            ),
            data: (rows) => _RewardsBody(rows: rows),
          ),
        ),
      ),
    );
  }
}

/// The deduction detail sheet body (used directly by widget tests too).
class PointsDeductionsDetailsSheet extends ConsumerWidget {
  /// Creates the detail sheet.
  const PointsDeductionsDetailsSheet({required this.period, super.key});

  /// Which period to read.
  final PointsSourcesPeriod period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final details = ref.watch(pointsDeductionDetailsProvider(period.wire));
    return _SheetFrame(
      icon: LucideIcons.arrowDown,
      title: l10n.pointsDeductionsDetailsTitle,
      subtitle: period == PointsSourcesPeriod.today
          ? l10n.pointsDeductionsToday
          : l10n.pointsDeductionsAll,
      isDeduction: true,
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        child: KeyedSubtree(
          key: ValueKey<String>('deductions-${details.isLoading}'),
          child: details.when(
            loading: () => const _SheetLoading(),
            error: (_, _) => _SheetError(
              onRetry: () =>
                  ref.invalidate(pointsDeductionDetailsProvider(period.wire)),
            ),
            data: (rows) => _DeductionsBody(rows: rows),
          ),
        ),
      ),
    );
  }
}

class _RewardsBody extends StatelessWidget {
  const _RewardsBody({required this.rows});

  final List<PointsRewardDetail> rows;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final t = KhatwaTokens.of(context);
    final gold = isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold;
    if (rows.isEmpty) {
      return _SheetEmpty(
        icon: LucideIcons.gift,
        message: l10n.pointsRewardsEmpty,
      );
    }
    final achievements = rows.where((r) => r.kind == 'achievement').toList();
    final encouragement = rows.where((r) => r.kind == 'encouragement').toList();
    final total = rows.fold<int>(0, (sum, r) => sum + r.points);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (achievements.isNotEmpty) ...[
          _GroupHeader(
            icon: LucideIcons.trophy,
            label: l10n.pointsRewardsAchievement,
            color: gold,
          ),
          for (final row in achievements)
            _DetailRow(
              key: ValueKey<String>('reward-${row.id}'),
              icon: row.reason == 'legacy_speed'
                  ? LucideIcons.clock
                  : LucideIcons.trophy,
              title: _rewardReason(l10n, row.reason),
              date: _dateLabel(row.earnedOn),
              amount: l10n.pointsAmount(row.points),
              color: gold,
            ),
          const SizedBox(height: 8),
        ],
        if (encouragement.isNotEmpty) ...[
          _GroupHeader(
            icon: LucideIcons.heart,
            label: l10n.pointsRewardsEncouragement,
            color: t.pri,
          ),
          for (final row in encouragement)
            _DetailRow(
              key: ValueKey<String>('reward-${row.id}'),
              icon: LucideIcons.gift,
              title: _rewardReason(l10n, row.reason),
              date: _dateLabel(row.earnedOn),
              amount: l10n.pointsAmount(row.points),
              color: t.pri,
            ),
          const SizedBox(height: 8),
        ],
        _DetailTotal(amount: l10n.pointsAmount(total), isDeduction: false),
      ],
    );
  }
}

class _DeductionsBody extends StatelessWidget {
  const _DeductionsBody({required this.rows});

  final List<PointsDeductionDetail> rows;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final t = KhatwaTokens.of(context);
    final danger = isDark ? KhatwaColors.heartDark : KhatwaColors.danger;
    if (rows.isEmpty) {
      return _SheetEmpty(
        icon: LucideIcons.arrowDown,
        message: l10n.pointsDeductionsEmpty,
      );
    }
    final total = rows.fold<int>(0, (sum, r) => sum + r.points);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in rows)
          _DetailRow(
            key: ValueKey<String>('deduction-${row.id}'),
            icon: switch (row.kind) {
              'absence' => LucideIcons.calendar,
              'freeze' => LucideIcons.snowflake,
              _ => LucideIcons.slidersHorizontal,
            },
            title: _deductionReason(l10n, row),
            date: _dateLabel(row.day ?? row.createdAt),
            amount: l10n.pointsLossAmount(row.points.abs()),
            color: danger,
          ),
        const SizedBox(height: 8),
        _DetailTotal(
          amount: l10n.pointsLossAmount(total.abs()),
          isDeduction: true,
        ),
      ],
    );
  }
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.isDeduction = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  final bool isDeduction;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDeduction
        ? (isDark ? KhatwaColors.heartDark : KhatwaColors.danger)
        : (isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 18, color: accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: KhatwaText.rowTitle(t.ink)
                        .copyWith(fontSize: 16.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: KhatwaText.body(t.muted).copyWith(fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const ValueKey<String>('points-details-close'),
              tooltip: l10n.close,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: Icon(LucideIcons.x, size: 19, color: t.muted),
            ),
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              style: KhatwaText.body(t.muted)
                  .copyWith(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.title,
    required this.date,
    required this.amount,
    required this.color,
    super.key,
  });

  final IconData icon;
  final String title;
  final String date;
  final String amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.13),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, softWrap: true, style: KhatwaText.rowTitle(t.ink)),
                if (date.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    date,
                    style: KhatwaText.body(t.muted).copyWith(fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              amount,
              textAlign: TextAlign.end,
              softWrap: true,
              style: KhatwaText.rowTitle(color),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailTotal extends StatelessWidget {
  const _DetailTotal({required this.amount, required this.isDeduction});

  final String amount;
  final bool isDeduction;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDeduction
        ? (isDark ? KhatwaColors.heartDark : KhatwaColors.danger)
        : (isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText);
    final fill = isDeduction
        ? accent.withValues(alpha: 0.10)
        : (isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: accent.withValues(alpha: 0.25)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.pointsRowTotal,
              style: KhatwaText.rowTitle(t.ink)
                  .copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              amount,
              textAlign: TextAlign.end,
              softWrap: true,
              style: TextStyle(
                fontSize: 17,
                height: 1.25,
                fontWeight: FontWeight.w800,
                color: accent,
                fontFamily: AppTheme.fontFamily,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetLoading extends StatelessWidget {
  const _SheetLoading();

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 34),
      child: Center(child: KhatwaSpinner(color: t.pri, size: 22)),
    );
  }
}

class _SheetError extends StatelessWidget {
  const _SheetError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: [
          Icon(LucideIcons.circleAlert, size: 26, color: t.muted),
          const SizedBox(height: 8),
          Text(
            l10n.errorLoadFailed,
            textAlign: TextAlign.center,
            style: KhatwaText.body(t.muted),
          ),
          const SizedBox(height: 12),
          KhatwaButton(label: l10n.retry, onPressed: onRetry, expand: false),
        ],
      ),
    );
  }
}

class _SheetEmpty extends StatelessWidget {
  const _SheetEmpty({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: t.soft, shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: t.pri),
          ),
          const SizedBox(height: 9),
          Text(
            message,
            textAlign: TextAlign.center,
            style: KhatwaText.body(t.muted),
          ),
        ],
      ),
    );
  }
}

String _rewardReason(AppLocalizations l10n, String reason) => switch (reason) {
  'full_week' => l10n.pointsRewardFullWeek,
  'khatmah' => l10n.pointsRewardKhatmah,
  'legacy_speed' => l10n.pointsRewardLegacySpeed,
  _ => l10n.pointsSourceRewards,
};

String _deductionReason(AppLocalizations l10n, PointsDeductionDetail row) {
  return switch (row.kind) {
    'absence' => l10n.pointsDeductionAbsence,
    'freeze' => l10n.pointsDeductionFreeze,
    _ =>
      row.reason.trim().isEmpty || row.reason == 'absence_penalty'
          ? l10n.pointsDeductionAdjustment
          : row.reason.trim(),
  };
}

String _dateLabel(DateTime? date) {
  if (date == null) return '';
  return '${date.day}/${date.month}/${date.year}';
}
