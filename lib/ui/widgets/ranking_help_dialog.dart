import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens «كيف يعمل الترتيب؟» — points and classifications explained.
Future<void> showRankingHelpDialog(BuildContext context) =>
    showKhatwaDialog<void>(
      context,
      barrierLabel: AppLocalizations.of(context).close,
      builder: (_) => const RankingHelpDialog(),
    );

/// The ranking help window: two tabs, «النقاط» and «التصنيفات».
class RankingHelpDialog extends StatefulWidget {
  /// Creates the window.
  const RankingHelpDialog({super.key});

  @override
  State<RankingHelpDialog> createState() => _RankingHelpDialogState();
}

class _RankingHelpDialogState extends State<RankingHelpDialog> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return KhatwaDialogCard(
      icon: LucideIcons.trophy,
      title: l10n.rankingHelpTitle,
      subtitle: l10n.rankingHelpIntro,
      closeLabel: l10n.close,
      onClose: () => Navigator.of(context).maybePop(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegTabs(
            labels: [l10n.rankingHelpTabPoints, l10n.rankingHelpTabBoards],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
            trackColor: t.soft,
            trackRadius: 999,
            thumbColor: t.card,
            thumbRadius: 999,
            thumbShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
            selectedColor: t.pri,
            unselectedColor: t.muted,
            labelStyle: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              fontFamily: AppTheme.fontFamily,
            ),
            minHeight: 40,
          ),
          const SizedBox(height: 14),
          if (_tab == 0) _PointsTab(l10n: l10n) else _BoardsTab(l10n: l10n),
          const SizedBox(height: 18),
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

class _PointsTab extends StatelessWidget {
  const _PointsTab({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: t.soft,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    l10n.rankingHelpMaxDaily,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                      color: t.ink,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        l10n.rankingHelpMaxDailyLabel,
                        style: TextStyle(
                          fontSize: 12,
                          color: t.muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: SizedBox(
                  height: 8,
                  child: Row(
                    children: [
                      Expanded(flex: 40, child: ColoredBox(color: t.pri)),
                      Expanded(flex: 30, child: ColoredBox(color: t.gold)),
                      Expanded(
                        flex: 30,
                        child: ColoredBox(
                          color: isDark
                              ? KhatwaColors.freezeBlue
                              : KhatwaColors.info,
                        ),
                      ),
                      Expanded(
                        flex: 10,
                        child: ColoredBox(
                          color: isDark
                              ? KhatwaColors.heartDark
                              : KhatwaColors.heart,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionHeading(
          title: l10n.rankingHelpWirdTitle,
          trailing: l10n.rankingHelpWirdCap,
        ),
        _HelpRow(
          icon: LucideIcons.fileText,
          title: l10n.rankingHelpWirdPage,
          value: l10n.rankingHelpWirdPageValue,
        ),
        _HelpRow(
          icon: LucideIcons.history,
          title: l10n.rankingHelpPointBacklog,
          value: l10n.rankingHelpPointBacklogValue,
        ),
        const SizedBox(height: 14),
        _SectionHeading(
          title: l10n.rankingHelpExtraTitle,
          trailing: l10n.rankingHelpExtraCap,
        ),
        _HelpRow(
          icon: LucideIcons.bookPlus,
          title: l10n.rankingHelpExtraPage,
          value: l10n.rankingHelpExtraPageValue,
        ),
        const SizedBox(height: 14),
        _SectionHeading(
          title: l10n.rankingHelpAdhkarTitle,
          trailing: l10n.rankingHelpAdhkarCap,
        ),
        _HelpRow(
          icon: LucideIcons.sunrise,
          title: l10n.rankingHelpAdhkarMorning,
          value: l10n.rankingHelpAdhkarMorningValue,
        ),
        _HelpRow(
          icon: LucideIcons.moon,
          title: l10n.rankingHelpAdhkarEvening,
          value: l10n.rankingHelpAdhkarEveningValue,
        ),
        _HelpRow(
          icon: LucideIcons.sparkles,
          title: l10n.rankingHelpAdhkarSleep,
          value: l10n.rankingHelpAdhkarSleepValue,
        ),
        _HelpRow(
          icon: LucideIcons.sparkles,
          title: l10n.rankingHelpAdhkarAfterPrayer,
          value: l10n.rankingHelpAdhkarAfterPrayerValue,
        ),
        const SizedBox(height: 14),
        _SectionHeading(
          title: l10n.rankingHelpStreakPointsTitle,
          trailing: l10n.rankingHelpStreakPointsCap,
        ),
        _HelpRow(
          icon: LucideIcons.flame,
          title: l10n.rankingHelpStreakPoint,
          value: l10n.rankingHelpStreakPointValue,
        ),
        const SizedBox(height: 14),
        _SectionHeading(title: l10n.rankingHelpRewardsTitle),
        _HelpRow(
          icon: LucideIcons.calendarCheck,
          title: l10n.rankingHelpRewardWeek,
          value: l10n.rankingHelpRewardWeekValue,
        ),
        _HelpRow(
          icon: LucideIcons.bookOpenCheck,
          title: l10n.rankingHelpRewardKhatmah,
          value: l10n.rankingHelpRewardKhatmahValue,
        ),
        const SizedBox(height: 14),
        _SectionHeading(title: l10n.rankingHelpFairnessTitle),
        _HelpRow(
          icon: LucideIcons.timer,
          title: l10n.rankingHelpFairPage,
          value: l10n.rankingHelpFairPageValue,
        ),
        _HelpRow(
          icon: LucideIcons.copyCheck,
          title: l10n.rankingHelpFairOnce,
          value: l10n.rankingHelpFairOnceValue,
        ),
        _HelpRow(
          icon: LucideIcons.snowflake,
          title: l10n.rankingHelpFairFreeze,
          value: l10n.rankingHelpFairFreezeValue,
        ),
        _HelpRow(
          icon: LucideIcons.scale,
          title: l10n.rankingHelpFairTie,
          value: l10n.rankingHelpFairTieValue,
        ),
      ],
    );
  }
}

class _BoardsTab extends StatelessWidget {
  const _BoardsTab({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HelpRow(
          icon: LucideIcons.fileText,
          title: l10n.rankPages,
          value: l10n.rankingHelpPagesDetail,
        ),
        _HelpRow(
          icon: LucideIcons.star,
          title: l10n.rankPoints,
          value: l10n.rankingHelpPointsDetail,
        ),
        _HelpRow(
          icon: LucideIcons.bookOpenCheck,
          title: l10n.rankKhatmahs,
          value: l10n.rankingHelpKhatmahsNewDetail,
        ),
        _HelpRow(
          icon: LucideIcons.flame,
          title: l10n.streak,
          value: l10n.rankingHelpStreakNewDetail,
        ),
        _HelpRow(
          icon: LucideIcons.userPlus,
          title: l10n.globalSortInvitations,
          value: l10n.rankingHelpInvitesNewDetail,
        ),
        _HelpRow(
          icon: LucideIcons.trendingUp,
          title: l10n.rankingHelpMovementTitle,
          value: l10n.rankingHelpMovementDetail,
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: t.pri,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: t.goldText,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
        ],
      ),
    );
  }
}

class _HelpRow extends StatelessWidget {
  const _HelpRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: t.soft,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 17, color: t.pri),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.45,
                    color: t.ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.55,
                    color: t.muted,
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
