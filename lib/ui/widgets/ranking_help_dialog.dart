import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens «كيف يُحسب الترتيب؟» — the explanation of the five boards (owner,
/// 2026-12-13).
///
/// One window for the whole ranking tab, opened from the «؟» beside the filter
/// at the top: the boards' own meanings are a question about the *screen*, not
/// about invitations.
Future<void> showRankingHelpDialog(BuildContext context) =>
    showKhatwaDialog<void>(
      context,
      barrierLabel: AppLocalizations.of(context).close,
      builder: (_) => const RankingHelpDialog(),
    );

/// The five boards, each with its glyph, its name and one plain sentence.
///
/// Drawn on `KhatwaDialogCard` — the same card, medallion, ink and muted tones
/// as every other window — so it follows day and night like the rest of the
/// app. The rows are one list with hairlines between them, not five boxes
/// inside a box, and every tile is tinted the same way: the boards are peers,
/// and the gold/emerald mix of the first version made one of them look chosen.
class RankingHelpDialog extends StatelessWidget {
  /// Creates the window.
  const RankingHelpDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final emerald = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;

    final boards = <({IconData icon, String title, String detail})>[
      (
        icon: LucideIcons.star,
        title: l10n.globalSortTotalPoints,
        detail: l10n.rankingHelpTotalDetail,
      ),
      (
        icon: LucideIcons.bookOpen,
        title: l10n.globalSortKhatmahs,
        detail: l10n.rankingHelpKhatmahsDetail,
      ),
      (
        icon: LucideIcons.activity,
        title: l10n.globalSortPeriodic,
        detail: l10n.rankingHelpPeriodicDetail,
      ),
      (
        icon: LucideIcons.flame,
        title: l10n.streak,
        detail: l10n.rankingHelpStreakDetail,
      ),
      (
        icon: LucideIcons.gift,
        title: l10n.globalSortInvitations,
        detail: l10n.rankingHelpInvitesDetail,
      ),
    ];

    return KhatwaDialogCard(
      icon: LucideIcons.trophy,
      title: l10n.rankingHelpTitle,
      subtitle: l10n.rankingHelpIntro,
      closeLabel: l10n.close,
      onClose: () => Navigator.of(context).maybePop(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < boards.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 18, thickness: 1, color: line),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: soft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(boards[i].icon, size: 19, color: emerald),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        boards[i].title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: ink,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        boards[i].detail,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.7,
                          color: muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          // The tie rule, in its own soft strip: it is about all five.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: soft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(LucideIcons.scale, size: 15, color: muted),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.rankingHelpFootnote,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.75,
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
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
