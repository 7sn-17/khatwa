import 'dart:math' as math;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// «تفصيل نقاط اليوم» — the card that says what a day's score was made of.
///
/// Four parts, each the server's own number (`my_stats`): the wird's own pages,
/// the speed bonus (before noon, and the day's first three places), the
/// mazayada, and the flat attendance for finishing the wird. Nothing is
/// recomputed here except the proportions the donut draws, so the card can
/// never disagree with the ledger the ranking is built on.
///
/// The donut carries the share that came from reading, the rows carry each part
/// with its own colour and glyph, and the total sits at the bottom in the app's
/// gold-on-emerald. A day that has earned nothing yet gets the gentle empty
/// state instead of a donut of zeros.
class PointsBreakdownCard extends StatelessWidget {
  /// Creates the breakdown card.
  const PointsBreakdownCard({required this.breakdown, super.key});

  /// The day's four parts and its total.
  final UiPointsBreakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The four parts, in the order a member reads them: the wird, the speed
    // bonus, the mazayada, and the attendance a scored day always carries.
    final parts = <_Part>[
      _Part(
        icon: LucideIcons.bookOpen,
        label: l10n.pointsRowWird,
        value: breakdown.wird,
        color: tokens.pri,
      ),
      _Part(
        icon: LucideIcons.clock,
        label: l10n.pointsRowSpeed,
        value: breakdown.speed,
        color: isDark ? KhatwaColors.freezeBlue : KhatwaColors.info,
      ),
      _Part(
        icon: LucideIcons.gavel,
        label: l10n.pointsRowMazayada,
        value: breakdown.mazayada,
        color: isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold,
      ),
      _Part(
        icon: LucideIcons.badgeCheck,
        label: l10n.pointsRowAttendance,
        value: breakdown.attendance,
        color: isDark ? KhatwaColors.heartDark : KhatwaColors.heart,
      ),
    ];
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: tokens.card,
        border: Border.all(color: tokens.line),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(LucideIcons.trophy, size: 18, color: tokens.pri),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  l10n.pointsBreakdownTitle,
                  style: KhatwaText.rowTitle(tokens.ink),
                ),
              ),
              _TodayChip(label: l10n.pointsBreakdownToday, tokens: tokens),
            ],
          ),
          const SizedBox(height: 12),
          if (breakdown.total <= 0)
            _Empty(message: l10n.pointsEmpty)
          else ...<Widget>[
            Center(
              child: _Donut(
                fractions: <double>[
                  for (final part in parts) part.value.toDouble(),
                ],
                colors: <Color>[for (final part in parts) part.color],
                readingShare: breakdown.readingShare,
                caption: l10n.pointsFromReading,
                ink: tokens.ink,
                muted: tokens.muted,
                soft: tokens.soft,
              ),
            ),
            const SizedBox(height: 14),
            for (final part in parts)
              _PartRow(
                part: part,
                amount: l10n.pointsAmount(part.value),
                ink: tokens.ink,
                muted: tokens.muted,
              ),
            const SizedBox(height: 6),
            Divider(color: tokens.line, height: 1),
            const SizedBox(height: 10),
            _TotalRow(
              label: l10n.pointsRowTotal,
              amount: l10n.pointsAmount(breakdown.total),
              isDark: isDark,
            ),
          ],
        ],
      ),
    );
  }
}

/// One part of the day: its glyph, its label, its value and its colour — the
/// same colour its slice has in the donut.
class _Part {
  const _Part({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int value;
  final Color color;
}

/// The «اليوم» chip, so the card always says which day it is about.
class _TodayChip extends StatelessWidget {
  const _TodayChip({required this.label, required this.tokens});

  final String label;
  final KhatwaTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.soft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: KhatwaText.rowSub(tokens.pri)),
    );
  }
}

/// One row of the breakdown: a tinted circle with its glyph, the label, and the
/// value (+N) in the part's own colour.
class _PartRow extends StatelessWidget {
  const _PartRow({
    required this.part,
    required this.amount,
    required this.ink,
    required this.muted,
  });

  final _Part part;
  final String amount;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final zero = part.value <= 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: part.color.withValues(alpha: zero ? 0.08 : 0.14),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(part.icon, size: 16, color: zero ? muted : part.color),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(part.label, style: KhatwaText.rowTitle(ink))),
          const SizedBox(width: 8),
          Text(amount, style: KhatwaText.rowTitle(zero ? muted : part.color)),
        ],
      ),
    );
  }
}

/// The day's total, in the app's own gold-on-emerald.
class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.label,
    required this.amount,
    required this.isDark,
  });

  final String label;
  final String amount;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final accent = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final gold = isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
          colors: <Color>[
            if (isDark) KhatwaColors.darkSoft else KhatwaColors.lightSoft,
            if (isDark) KhatwaColors.goldSoftDark else KhatwaColors.goldSoft,
          ],
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: KhatwaText.rowTitle(accent)
                  .copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            amount,
            style: KhatwaText.rowTitle(gold)
                .copyWith(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// The gentle nothing-yet state: one glyph and one sentence, inside the card.
class _Empty extends StatelessWidget {
  const _Empty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: <Widget>[
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: tokens.soft,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(LucideIcons.bookOpen, size: 22, color: tokens.pri),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: KhatwaText.body(tokens.muted),
          ),
        ],
      ),
    );
  }
}

/// The little donut: one arc per part, and the reading share in the middle.
class _Donut extends StatelessWidget {
  const _Donut({
    required this.fractions,
    required this.colors,
    required this.readingShare,
    required this.caption,
    required this.ink,
    required this.muted,
    required this.soft,
  });

  /// The four values, in the rows' order. A part of 0 is simply not drawn.
  final List<double> fractions;
  final List<Color> colors;

  /// How much of the day came from reading (the wird's pages and the mazayada).
  final double readingShare;

  /// The caption under the share («من القراءة»).
  final String caption;

  final Color ink;
  final Color muted;

  /// The ring's own track, so the arcs read as a ring on the card.
  final Color soft;

  @override
  Widget build(BuildContext context) {
    final total = fractions.fold<double>(0, (a, v) => a + v);
    final slices = <_Slice>[
      for (var i = 0; i < fractions.length; i++)
        if (fractions[i] > 0 && total > 0)
          (fraction: fractions[i] / total, color: colors[i]),
    ];
    return SizedBox(
      width: 124,
      height: 124,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          CustomPaint(
            size: const Size.square(124),
            painter: _DonutPainter(soft: soft, slices: slices),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '${(readingShare * 100).round()}%',
                style: KhatwaText.rowTitle(ink)
                    .copyWith(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              Text(
                caption,
                style: KhatwaText.body(muted).copyWith(fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One coloured arc of the donut. A record, so `==` is structural and the
/// painter can compare what it drew last time.
typedef _Slice = ({double fraction, Color color});

/// Draws the ring: a soft track, then each part's arc, with a small gap between
/// them so the parts read as separate.
class _DonutPainter extends CustomPainter {
  const _DonutPainter({required this.soft, required this.slices});

  final Color soft;
  final List<_Slice> slices;

  @override
  void paint(Canvas canvas, Size size) {
    const thickness = 13.0;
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
    // A gap big enough to see, small enough not to swallow a small slice.
    const gap = 0.05;
    var start = -math.pi / 2;
    for (final slice in slices) {
      final sweep = 2 * math.pi * slice.fraction;
      canvas.drawArc(
        rect,
        start + gap / 2,
        math.max(sweep - gap, sweep * 0.6),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = thickness
          ..strokeCap = StrokeCap.round
          ..color = slice.color,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) {
    if (old.soft != soft || old.slices.length != slices.length) return true;
    for (var i = 0; i < slices.length; i++) {
      if (old.slices[i] != slices[i]) return true;
    }
    return false;
  }
}
