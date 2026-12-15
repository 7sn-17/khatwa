import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens «كيف يُحسب الترتيب؟» — the explanation of the points and the five
/// boards (owner, 2026-12-13; expanded 2026-12-15).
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

/// What a point is made of, then what each of the five boards ranks.
///
/// The first version answered "which board is which" and nothing else, so the
/// question the screen actually raises — «من أين جاءت هذه النقاط؟» — was left
/// open. It now opens with the economy itself, in the order a day happens:
/// finishing, the pages read, finishing before noon, being one of the first
/// three, then extra reading — and the two things that pay nothing, said
/// plainly rather than left to be discovered.
///
/// Drawn on `KhatwaDialogCard` — the same card, medallion, ink and muted tones
/// as every other window — so it follows day and night like the rest of the
/// app. Sections are separated by their own headings and space, never by rules
/// or boxes, and every tile is tinted the same way: the boards are peers.
class RankingHelpDialog extends StatelessWidget {
  /// Creates the window.
  const RankingHelpDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final emerald = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final goldText = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
    final goldSoft = isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft;

    final points = <({String label, String value})>[
      (
        label: l10n.rankingHelpPointFinish,
        value: l10n.rankingHelpPointFinishValue,
      ),
      (
        label: l10n.rankingHelpPointPages,
        value: l10n.rankingHelpPointPagesValue,
      ),
      (
        label: l10n.rankingHelpPointEarly,
        value: l10n.rankingHelpPointEarlyValue,
      ),
      (
        label: l10n.rankingHelpPointOrder,
        value: l10n.rankingHelpPointOrderValue,
      ),
      (
        label: l10n.rankingHelpPointMazayada,
        value: l10n.rankingHelpPointMazayadaValue,
      ),
      (
        label: l10n.rankingHelpPointBacklog,
        value: l10n.rankingHelpPointBacklogValue,
      ),
    ];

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
          _SectionTitle(l10n.rankingHelpPointsTitle, color: emerald),
          const SizedBox(height: 6),
          Text(
            l10n.rankingHelpPointsIntro,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.7,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 10),
          // The six sources, in the order a day happens. One soft ground for
          // all of them: they are one list, not six boxes.
          Container(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 13),
            decoration: BoxDecoration(
              color: soft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < points.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(height: 11),
                  Text(
                    points[i].label,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: ink,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // The number has its own line, so a long sentence never
                  // squeezes it and a large font never clips either.
                  Text(
                    points[i].value,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      fontWeight: FontWeight.w800,
                      color: goldText,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 9),
          // The day's range, so a member can check their own arithmetic.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: goldSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(LucideIcons.coins, size: 15, color: goldText),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.rankingHelpPointsTotal,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.7,
                      fontWeight: FontWeight.w700,
                      color: goldText,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          Text(
            l10n.rankingHelpPointsNote,
            style: TextStyle(
              fontSize: 11,
              height: 1.7,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 20),
          _SectionTitle(l10n.rankingHelpBoardsTitle, color: emerald),
          const SizedBox(height: 10),
          for (var i = 0; i < boards.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 12),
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
          const SizedBox(height: 20),
          _SectionTitle(l10n.rankingHelpTieTitle, color: emerald),
          const SizedBox(height: 6),
          Text(
            l10n.rankingHelpFootnote,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.75,
              color: muted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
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

/// A section's own heading inside the window.
///
/// Weight and colour, not a rule: the owner's register has no decorative lines,
/// and a heading that shouts is enough to separate two lists.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w800,
      color: color,
      letterSpacing: 0.1,
      fontFamily: AppTheme.fontFamily,
    ),
  );
}
