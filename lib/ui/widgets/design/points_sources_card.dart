import 'dart:math' as math;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// «مصدر النقاط» — the lifetime breakdown into the five economy sources.
class PointsSourcesCard extends StatelessWidget {
  /// Creates the card.
  const PointsSourcesCard({required this.sources, super.key});

  /// The server's own five totals.
  final PointsSources sources;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final parts = <_SourcePart>[
      _SourcePart(
        icon: LucideIcons.bookOpen,
        label: l10n.pointsSourceWird,
        value: sources.wird,
        color: t.pri,
      ),
      _SourcePart(
        icon: LucideIcons.bookPlus,
        label: l10n.pointsSourceExtra,
        value: sources.extra,
        color: isDark ? KhatwaColors.goldTextDark : KhatwaColors.gold,
      ),
      _SourcePart(
        icon: LucideIcons.sunrise,
        label: l10n.pointsSourceAdhkar,
        value: sources.adhkar,
        color: isDark ? KhatwaColors.freezeBlue : KhatwaColors.info,
      ),
      _SourcePart(
        icon: LucideIcons.flame,
        label: l10n.pointsSourceStreak,
        value: sources.streak,
        color: isDark ? KhatwaColors.heartDark : KhatwaColors.heart,
      ),
      _SourcePart(
        icon: LucideIcons.gift,
        label: l10n.pointsSourceRewards,
        value: sources.rewards,
        color: isDark ? KhatwaColors.successBright : KhatwaColors.success,
      ),
    ];
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.pieChart, size: 18, color: t.pri),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  l10n.pointsSourcesTitle,
                  style: KhatwaText.rowTitle(t.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (sources.total <= 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                l10n.pointsEmpty,
                textAlign: TextAlign.center,
                style: KhatwaText.body(t.muted),
              ),
            )
          else ...[
            Center(
              child: _SourcesDonut(
                parts: parts,
                total: sources.total,
                ink: t.ink,
                muted: t.muted,
                soft: t.soft,
              ),
            ),
            const SizedBox(height: 12),
            for (final part in parts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: part.color.withValues(
                          alpha: part.value <= 0 ? 0.08 : 0.14,
                        ),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        part.icon,
                        size: 16,
                        color: part.value <= 0 ? t.muted : part.color,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        part.label,
                        style: KhatwaText.rowTitle(t.ink),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      l10n.pointsAmount(part.value),
                      style: KhatwaText.rowTitle(
                        part.value <= 0 ? t.muted : part.color,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Divider(color: t.line, height: 1),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: [
                    t.soft,
                    if (isDark)
                      KhatwaColors.goldSoftDark
                    else
                      KhatwaColors.goldSoft,
                  ],
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.pointsRowTotal,
                      style: KhatwaText.rowTitle(t.pri)
                          .copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l10n.pointsAmount(sources.total),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: isDark
                          ? KhatwaColors.goldTextDark
                          : KhatwaColors.goldText,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SourcePart {
  const _SourcePart({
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
    final slices = <({double fraction, Color color})>[
      for (final p in parts)
        if (p.value > 0)
          (fraction: p.value / (total <= 0 ? 1 : total), color: p.color),
    ];
    return SizedBox(
      width: 124,
      height: 124,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size.square(124),
            painter: _SourcesDonutPainter(soft: soft, slices: slices),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$total',
                style: KhatwaText.rowTitle(ink)
                    .copyWith(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              Text(
                l10nTotal(context),
                style: KhatwaText.body(muted).copyWith(fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String l10nTotal(BuildContext context) =>
      AppLocalizations.of(context).pointsRowTotal;
}

class _SourcesDonutPainter extends CustomPainter {
  const _SourcesDonutPainter({required this.soft, required this.slices});

  final Color soft;
  final List<({double fraction, Color color})> slices;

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
  bool shouldRepaint(_SourcesDonutPainter old) {
    if (old.soft != soft || old.slices.length != slices.length) return true;
    for (var i = 0; i < slices.length; i++) {
      if (old.slices[i] != slices[i]) return true;
    }
    return false;
  }
}
