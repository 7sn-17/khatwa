import 'dart:math' as math;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/my_freeze.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The streak-freeze card on the member's statistics screen.
///
/// Shows the earned stock, total earned, current commitment days and an
/// animated progress toward the next freeze. Every number is the server's
/// (`my_freeze`); the calm ice animation respects reduce-motion.
class FreezeCard extends StatefulWidget {
  /// Creates the card.
  const FreezeCard({required this.state, super.key});

  /// The server's freeze state.
  final MyFreeze state;

  @override
  State<FreezeCard> createState() => _FreezeCardState();
}

class _FreezeCardState extends State<FreezeCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  var _started = false;
  var _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!_started) {
      _started = true;
      if (_reduceMotion) {
        _ambient.value = 0.35;
      } else {
        _ambient.repeat();
      }
    }
    if (_reduceMotion) {
      _ambient
        ..stop()
        ..value = 0.35;
    } else if (!_ambient.isAnimating) {
      _ambient.repeat();
    }
  }

  @override
  void dispose() {
    _ambient.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final state = widget.state;
    final iceBg = Color.alphaBlend(
      t.sicBlueBg.withValues(alpha: t.isDark ? 0.55 : 0.72),
      t.card,
    );
    final iceFg = t.sicBlueFg;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Color.alphaBlend(
            iceFg.withValues(alpha: t.isDark ? 0.28 : 0.18),
            t.line,
          ),
        ),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: <Color>[
            t.card,
            Color.alphaBlend(iceBg.withValues(alpha: 0.9), t.card),
          ],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _FreezeSparklesPainter(
                  animation: _ambient,
                  reduceMotion: _reduceMotion,
                  color: iceFg,
                  isDark: t.isDark,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    _Medallion(
                      animation: _ambient,
                      reduceMotion: _reduceMotion,
                      background: iceBg,
                      foreground: iceFg,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.freezeCardTitle,
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                              color: t.ink,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            l10n.freezeCardSubtitle,
                            style: TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 11.5,
                              height: 1.5,
                              color: t.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _AvailableBadge(
                      count: state.available,
                      background: iceBg,
                      foreground: iceFg,
                      ink: t.ink,
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                _ProgressPanel(
                  state: state,
                  iceFg: iceFg,
                  iceBg: iceBg,
                  card: t.card,
                  line: t.line,
                  ink: t.ink,
                  muted: t.muted,
                  isDark: t.isDark,
                  reduceMotion: _reduceMotion,
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _MiniFact(
                        icon: LucideIcons.snowflake,
                        label: l10n.freezeEarnedTotalLabel,
                        value: '${state.earnedTotal}',
                        color: iceFg,
                        background: iceBg,
                        ink: t.ink,
                        muted: t.muted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _MiniFact(
                        icon: state.streakFrozen
                            ? LucideIcons.snowflake
                            : LucideIcons.check,
                        label: state.streakFrozen
                            ? l10n.freezeFrozenToday
                            : l10n.freezeCommitmentDaysLabel,
                        value: state.streakFrozen
                            ? l10n.freezeProtectedShort
                            : l10n.freezeDaysShort(state.commitmentDays),
                        color: state.streakFrozen ? iceFg : t.pri,
                        background: state.streakFrozen ? iceBg : t.soft,
                        ink: t.ink,
                        muted: t.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: t.card.withValues(alpha: t.isDark ? 0.45 : 0.72),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.line.withValues(alpha: 0.7)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(LucideIcons.info, size: 14, color: t.muted),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          l10n.freezeAutoNote,
                          style: TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: 11,
                            height: 1.65,
                            color: t.muted,
                          ),
                        ),
                      ),
                    ],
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

class _Medallion extends StatelessWidget {
  const _Medallion({
    required this.animation,
    required this.reduceMotion,
    required this.background,
    required this.foreground,
  });

  final Animation<double> animation;
  final bool reduceMotion;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final wave = reduceMotion
            ? 0.0
            : math.sin(animation.value * math.pi * 2);
        return Transform.rotate(
          angle: reduceMotion ? 0 : animation.value * 1.1,
          child: Transform.scale(scale: 1 + wave * 0.025, child: child),
        );
      },
      child: Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: background,
          border: Border.all(
            color: foreground.withValues(alpha: t.isDark ? 0.42 : 0.28),
          ),
        ),
        child: Icon(LucideIcons.snowflake, size: 25, color: foreground),
      ),
    );
  }
}

class _AvailableBadge extends StatelessWidget {
  const _AvailableBadge({
    required this.count,
    required this.background,
    required this.foreground,
    required this.ink,
  });

  final int count;
  final Color background;
  final Color foreground;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 64),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: foreground.withValues(alpha: 0.24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TweenAnimationBuilder<int>(
            tween: IntTween(begin: 0, end: count),
            duration: const Duration(milliseconds: 550),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Text(
              '$value',
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 21,
                fontWeight: FontWeight.w800,
                height: 1.1,
                color: ink,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 1),
          Text(
            l10n.freezeAvailableShort,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressPanel extends StatelessWidget {
  const _ProgressPanel({
    required this.state,
    required this.iceFg,
    required this.iceBg,
    required this.card,
    required this.line,
    required this.ink,
    required this.muted,
    required this.isDark,
    required this.reduceMotion,
  });

  final MyFreeze state;
  final Color iceFg;
  final Color iceBg;
  final Color card;
  final Color line;
  final Color ink;
  final Color muted;
  final bool isDark;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fraction = state.progressFraction;
    final remaining = state.nextRemainingDays;
    final remainingText = remaining == 1
        ? l10n.freezeDaysRemainingOne
        : l10n.freezeDaysRemainingMany(remaining);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      decoration: BoxDecoration(
        color: card.withValues(alpha: isDark ? 0.55 : 0.86),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: line.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.freezeNextTitle,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: iceBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  l10n.freezeNextNumber(state.nextFreezeNumber),
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: iceFg,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                l10n.freezeDaysProgress(
                  state.commitmentDays,
                  state.nextRequiredDays,
                ),
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                remainingText,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            label: l10n.freezeDaysProgress(
              state.commitmentDays,
              state.nextRequiredDays,
            ),
            value: '${(fraction * 100).round()}%',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 10,
                child: Stack(
                  children: <Widget>[
                    ColoredBox(color: iceBg),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: fraction),
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 850),
                      curve: const Cubic(0.2, 0.85, 0.25, 1),
                      builder: (context, value, _) {
                        return FractionallySizedBox(
                          widthFactor: value,
                          alignment: AlignmentDirectional.centerStart,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: <Color>[iceFg, tPri(context)],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color tPri(BuildContext context) => KhatwaTokens.of(context).pri;
}

class _MiniFact extends StatelessWidget {
  const _MiniFact({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.background,
    required this.ink,
    required this.muted,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final Color background;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: background.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: color.withValues(alpha: 0.16)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 10,
                    height: 1.35,
                    color: muted,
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

class _FreezeSparklesPainter extends CustomPainter {
  _FreezeSparklesPainter({
    required this.animation,
    required this.reduceMotion,
    required this.color,
    required this.isDark,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final bool reduceMotion;
  final Color color;
  final bool isDark;

  static const _points = <(double, double, double, double)>[
    (0.82, 0.12, 3.2, 0.10),
    (0.93, 0.36, 2.1, 0.55),
    (0.68, 0.06, 2.4, 0.78),
    (0.10, 0.72, 2.0, 0.32),
    (0.30, 0.52, 1.8, 0.65),
    (0.58, 0.30, 1.6, 0.42),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final baseAlpha = isDark ? 0.26 : 0.30;
    for (var i = 0; i < _points.length; i++) {
      final (px, py, radius, phase) = _points[i];
      final wave = reduceMotion
          ? 0.55
          : (math.sin((animation.value + phase) * math.pi * 2) + 1) / 2;
      final alpha = baseAlpha * (0.35 + wave * 0.65);
      final paint = Paint()..color = color.withValues(alpha: alpha);
      final center = Offset(size.width * px, size.height * py);
      canvas.drawCircle(center, radius * (0.75 + wave * 0.35), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FreezeSparklesPainter oldDelegate) =>
      oldDelegate.reduceMotion != reduceMotion ||
      oldDelegate.isDark != isDark ||
      oldDelegate.color != color;
}
