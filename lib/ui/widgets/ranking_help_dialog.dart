import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/premium_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens «كيف يُحسب الترتيب؟» — the explanation of the five boards.
///
/// One modal for the whole ranking tab, opened from the «؟» beside the filter
/// at the top (owner, 2026-12-13): the boards' own meanings are a question
/// about the *screen*, not about invitations, so they no longer hide behind the
/// invitation help.
Future<void> showRankingHelpDialog(BuildContext context) =>
    showKhatwaPremiumDialog<void>(
      context,
      builder: (_) => const RankingHelpDialog(),
    );

/// The five boards, each with its glyph, its name and one plain sentence.
class RankingHelpDialog extends StatelessWidget {
  /// Creates the modal.
  const RankingHelpDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rows = <_HelpRow>[
      _HelpRow(
        icon: LucideIcons.star,
        title: l10n.globalSortTotalPoints,
        detail: l10n.rankingHelpTotalDetail,
      ),
      _HelpRow(
        icon: LucideIcons.bookOpen,
        title: l10n.globalSortKhatmahs,
        detail: l10n.rankingHelpKhatmahsDetail,
      ),
      _HelpRow(
        icon: LucideIcons.activity,
        title: l10n.globalSortPeriodic,
        detail: l10n.rankingHelpPeriodicDetail,
        emerald: true,
      ),
      _HelpRow(
        icon: LucideIcons.flame,
        title: l10n.streak,
        detail: l10n.rankingHelpStreakDetail,
      ),
      _HelpRow(
        icon: LucideIcons.gift,
        title: l10n.globalSortInvitations,
        detail: l10n.rankingHelpInvitesDetail,
      ),
    ];

    return KhatwaPremiumModal(
      icon: LucideIcons.trophy,
      title: l10n.rankingHelpTitle,
      subtitle: l10n.rankingHelpIntro,
      trailing: PremiumClose(label: l10n.close),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < rows.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 10),
            rows[i],
          ],
          const SizedBox(height: 14),
          // The tie rule, said plainly: nobody is pushed down because their
          // name sorts later.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(
                  LucideIcons.scale,
                  size: 14,
                  color: PremiumTones.body,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  l10n.rankingHelpFootnote,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.75,
                    color: PremiumTones.body,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          KhatwaGoldButton(
            label: l10n.done,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }
}

/// One board: the tool tile, its name, and the sentence that defines it.
class _HelpRow extends StatelessWidget {
  const _HelpRow({
    required this.icon,
    required this.title,
    required this.detail,
    this.emerald = false,
  });

  final IconData icon;
  final String title;
  final String detail;

  /// Periodic activity is the one board about *today*, so it is the one drawn
  /// in the app's living emerald rather than in gold.
  final bool emerald;

  @override
  Widget build(BuildContext context) {
    final tone = emerald ? KhatwaColors.emeraldDark : PremiumTones.gold;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: PremiumTones.pane,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PremiumTones.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: tone.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: tone),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.7,
                    color: PremiumTones.body,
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
