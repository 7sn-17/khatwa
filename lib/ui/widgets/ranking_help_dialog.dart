import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens «كيف يُحسب الترتيب؟» — the explanation of the five boards (owner,
/// 2026-12-13).
///
/// One window for the whole ranking tab, opened from the «؟» beside the filter
/// at the top: the boards' own meanings are a question about the *screen*, not
/// about invitations, so they no longer hide behind the invitation help.
Future<void> showRankingHelpDialog(BuildContext context) =>
    showKhatwaDialog<void>(
      context,
      barrierLabel: AppLocalizations.of(context).close,
      builder: (_) => const RankingHelpDialog(),
    );

/// The five boards, each with its glyph, its name and one plain sentence.
///
/// Drawn on the app's **own** dialog surface — the same card, radius and shadow
/// every other window uses, with the tokens' ink and muted tones — because a
/// help window is part of the app, not a special place in it (owner,
/// 2026-12-13). The rows are a list with hairlines rather than five boxes
/// inside a box, which is what made it read as clutter, and every row is tinted
/// the same way.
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
    final emerald = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    // One tint for every row: the boards are peers, and the gold/emerald mix in
    // the first version made one of them look chosen.
    final tint = emerald.withValues(alpha: isDark ? 0.16 : 0.10);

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

    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 22),
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        constraints: const BoxConstraints(maxWidth: 400),
        decoration: BoxDecoration(
          color: isDark ? KhatwaColors.darkCard : Colors.white,
          borderRadius: BorderRadius.circular(26),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x6105140F),
              blurRadius: 70,
              offset: Offset(0, 30),
            ),
          ],
        ),
        child: KhatwaDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // The heading: a trophy over the title, then the one sentence
              // that says what the window is for.
              Center(
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: isDark
                        ? KhatwaColors.goldSoftDark
                        : KhatwaColors.goldSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(LucideIcons.trophy, size: 24, color: emerald),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.rankingHelpTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18.5,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.rankingHelpIntro,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.8,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 16),
              // The five boards: a list, not five boxes.
              for (var i = 0; i < boards.length; i++) ...<Widget>[
                if (i > 0) Divider(height: 18, thickness: 1, color: line),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: tint,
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
              const SizedBox(height: 16),
              // The tie rule, in its own soft strip: it is about all five.
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? KhatwaColors.darkSoft
                      : KhatwaColors.lightSoft,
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
              const SizedBox(height: 16),
              KhatwaButton(
                label: l10n.done,
                expand: true,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
