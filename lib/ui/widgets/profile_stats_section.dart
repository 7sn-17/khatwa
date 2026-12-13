import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The member's own four numbers — pages, points, freezes, khatmahs — and the
/// way into «إحصائياتي», drawn as **one block** (owner, 2026-12-13).
///
/// The button used to live under a «نشاطي» heading of its own, a screen away
/// from the numbers it explains. It now sits directly under the points card and
/// borrows that card's own styling (the soft surface and the 18 radius), so
/// reading a number and asking for the rest of it are one gesture apart.
///
/// Both halves open the same screen: the card has always been tappable, and the
/// button names what the tap does.
class ProfileStatsSection extends StatelessWidget {
  /// Creates the block.
  const ProfileStatsSection({
    required this.pages,
    required this.points,
    required this.freezes,
    required this.pagesLabel,
    required this.pointsLabel,
    required this.freezesLabel,
    required this.onOpenStatistics,
    this.khatmahs,
    super.key,
  });

  /// Read pages, or null while they are not measured yet (drawn as «—»).
  final int? pages;

  /// Lifetime points, or null while they are not measured yet.
  final int? points;

  /// Freezes in hand, or null while they are not measured yet.
  final int? freezes;

  /// Finished khatmahs — an achievement, never points.
  final int? khatmahs;

  /// Labels, from the member's own language.
  final String pagesLabel;
  final String pointsLabel;
  final String freezesLabel;

  /// Opens the statistics screen.
  final VoidCallback onOpenStatistics;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        ProfileStatsCard(
          pages: pages,
          points: points,
          freezes: freezes,
          khatmahs: khatmahs,
          pagesLabel: pagesLabel,
          pointsLabel: pointsLabel,
          freezesLabel: freezesLabel,
          onTap: onOpenStatistics,
        ),
        const SizedBox(height: 8),
        ProfileStatsEntry(onTap: onOpenStatistics),
      ],
    );
  }
}

/// The four-cell strip: four numbers split by hairlines, on the soft surface.
class ProfileStatsCard extends StatefulWidget {
  /// Creates the strip.
  const ProfileStatsCard({
    required this.pages,
    required this.points,
    required this.freezes,
    required this.pagesLabel,
    required this.pointsLabel,
    required this.freezesLabel,
    required this.onTap,
    this.khatmahs,
    super.key,
  });

  /// Null means **not measured yet**: the cell shows a dash, never a 0 that
  /// nothing read.
  final int? pages;
  final int? points;
  final int? freezes;

  /// Finished khatmahs — an achievement, never points.
  final int? khatmahs;
  final String pagesLabel;
  final String pointsLabel;
  final String freezesLabel;
  final VoidCallback onTap;

  @override
  State<ProfileStatsCard> createState() => _ProfileStatsCardState();
}

class _ProfileStatsCardState extends State<ProfileStatsCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    String show(int? value) => value == null ? '—' : '$value';
    final cells = <({String value, String label})>[
      (value: show(widget.pages), label: widget.pagesLabel),
      (value: show(widget.points), label: widget.pointsLabel),
      (value: show(widget.freezes), label: widget.freezesLabel),
      (value: show(widget.khatmahs), label: l10n.completedKhatmahsLabel),
    ];
    return AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: const Duration(milliseconds: 130),
      child: Material(
        color: soft,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (value) => setState(() => _pressed = value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
            child: Row(
              children: <Widget>[
                for (int i = 0; i < cells.length; i++) ...<Widget>[
                  if (i > 0) Container(width: 1, height: 32, color: line),
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        Text(
                          cells[i].value,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          cells[i].label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            height: 1.3,
                            color: muted,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «إحصائياتي» as a full-width button on the points card's own surface.
///
/// It carries the card's soft colour and 18 radius rather than the settings
/// rows' bordered card, because it belongs to the strip above it, not to the
/// list below.
class ProfileStatsEntry extends StatefulWidget {
  /// Creates the button.
  const ProfileStatsEntry({required this.onTap, super.key});

  /// Opens the statistics screen.
  final VoidCallback onTap;

  @override
  State<ProfileStatsEntry> createState() => _ProfileStatsEntryState();
}

class _ProfileStatsEntryState extends State<ProfileStatsEntry> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: const Duration(milliseconds: 130),
      child: Material(
        color: soft,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (value) => setState(() => _pressed = value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: <Widget>[
                Icon(LucideIcons.trendingUp, size: 18, color: pri),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n.myStatistics,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.myStatisticsSub,
                        style: TextStyle(
                          fontSize: 11,
                          color: muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(LucideIcons.chevronLeft, size: 16, color: muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The block's placeholder: the real card's geometry — radius 18, the row's
/// 11/4 padding and four cells split by hairlines — followed by the button's
/// own height, so swapping in the real numbers moves nothing.
class ProfileStatsSkeleton extends StatelessWidget {
  /// Creates the placeholder.
  const ProfileStatsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Column(
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.line),
          ),
          child: Row(
            children: <Widget>[
              for (int i = 0; i < 4; i++) ...<Widget>[
                if (i > 0) Container(width: 1, height: 32, color: t.line),
                const Expanded(
                  child: Column(
                    children: <Widget>[
                      KhatwaSkeleton.line(width: 28, height: 17),
                      SizedBox(height: 5),
                      KhatwaSkeleton.line(width: 46, height: 10),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        // The statistics button that sits under the card: its label and its
        // chevron, not an empty bar (owner's report, 2026-12-14).
        Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.line),
          ),
          child: const Row(
            children: <Widget>[
              KhatwaSkeleton.line(width: 104, height: 12),
              Spacer(),
              KhatwaSkeleton.circle(size: 18),
            ],
          ),
        ),
      ],
    );
  }
}
