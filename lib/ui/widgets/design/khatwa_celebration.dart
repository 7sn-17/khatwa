import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/logic/providers/effects_controller.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The tone of a special-moment card, which decides the ring and icon colour.
enum FxTone { success, gold, ice, danger }

extension FxToneColor on FxTone {
  /// The tone's colour, brightness-aware: the success green is `--ok`
  /// (#1E8E5A) in light mode, but on the dark card (#142520) that green is
  /// nearly invisible — HTML dark `--pri` (#4CC5A5) is the readable equivalent
  /// there. Gold, ice and danger are bright enough in both themes.
  Color colorFor(bool isDark) => switch (this) {
    FxTone.success => isDark ? KhatwaColors.emeraldDark : KhatwaColors.success,
    FxTone.gold => KhatwaColors.gold,
    FxTone.ice => isDark ? KhatwaColors.emeraldDark : KhatwaColors.freezeBlue,
    FxTone.danger => isDark ? const Color(0xFFE08A82) : KhatwaColors.danger,
  };
}

/// The app's **one** special-moment card: a dimmed backdrop, a springing card,
/// a ring that draws itself around an icon, and — when the moment is a
/// celebration — a confetti burst.
///
/// ## Why there is exactly one of these
///
/// This card used to exist **five** times: here, in
/// `navigation_and_feedback.dart`, and as local copies in the group screen, the
/// wird screen and admin settings. Every fix for "the card flashes a black
/// square" was applied to whichever copy the reporter happened to be looking
/// at, so the bug kept returning on a different screen. They are now one, and
/// `test/ui/fx_single_implementation_test.dart` fails the build if a second
/// ring painter or a local copy is ever written again.
///
/// ## Why it holds no per-frame layer
///
/// The black square was a `saveLayer` the GPU composited as black on the
/// opening frames. `Opacity` and `BackdropFilter` are what open one, so:
///
/// * there is **no `Opacity` anywhere in this tree** — every fade is the alpha
///   of the colour being painted (backdrop, icon, ring, and each confetti
///   piece), which costs no layer at all;
/// * there is **no `BackdropFilter` and no `ClipRRect`** — the confetti is
///   clipped *inside* its painter, on the same canvas;
/// * there is **one `AnimationController`**; every phase is an interval of it,
///   so no extra ticker runs beside it;
/// * the card is wrapped in a `RepaintBoundary` and carries no animated
///   shadow. Transforms (translate/scale/rotate) composite without a
///   `saveLayer`.
///
/// The first frame is therefore already correct: the card ground, and the ring
/// **track** at progress 0, with the icon painted at alpha 0 rather than
/// absent.
class KhatwaCelebration extends StatefulWidget {
  /// Builds the card. Rendered inline (inside a screen's `Stack`) by a screen
  /// that hides it itself, or placed on an overlay by [show].
  const KhatwaCelebration({
    super.key,
    required this.title,
    required this.detail,
    this.icon = LucideIcons.users,
    this.iconWidget,
    this.tone = FxTone.success,
    this.confetti = true,
    this.onTap,
  });

  /// The 19px bold title, e.g. «تمّت الختمة».
  final String title;

  /// The 13.5px muted line under the title.
  final String detail;

  /// The 44px icon inside the ring.
  final IconData icon;

  /// A glyph widget for a moment that has an approved mark of its own which is
  /// not in the icon fonts (the suggestions board passes the Megaphone 02).
  /// When given it replaces [icon] inside the ring, so a caller that draws its
  /// own mark must pass it a widget that tints itself.
  final Widget? iconWidget;

  /// Which colour the ring and the icon wear.
  final FxTone tone;

  /// Whether the confetti burst plays. A plain confirmation (a saved setting,
  /// a deleted group) does not need it; a celebration does.
  final bool confetti;

  /// When given, tapping the overlay dismisses it. When null the overlay only
  /// absorbs pointers, which is how the create screen uses it (its own timer
  /// hides the card once it has played).
  final VoidCallback? onTap;

  /// Shows [KhatwaCelebration] as an overlay: one at a time (anything already
  /// showing is dismissed first), tap anywhere to dismiss, and an auto-hide
  /// after [duration].
  ///
  /// The entry is registered with [KhatwaOverlays] so the system back button
  /// closes the card before it pops the screen under it.
  static void show(
    BuildContext context, {
    required String title,
    required String detail,
    IconData icon = LucideIcons.users,
    Widget? iconWidget,
    FxTone tone = FxTone.success,
    bool confetti = true,
    Duration duration = const Duration(milliseconds: 1750),
  }) {
    final overlay = Overlay.of(context);
    // One at a time: dismiss whatever is showing first.
    dismiss();
    var dismissed = false;
    late OverlayEntry entry;
    Timer? timer;
    void close() {
      if (dismissed) return;
      dismissed = true;
      timer?.cancel();
      if (_dismissCurrent == close) _dismissCurrent = null;
      KhatwaOverlays.setFxActive(false);
      if (entry.mounted) entry.remove();
    }

    _dismissCurrent = close;
    entry = OverlayEntry(
      builder: (context) => KhatwaCelebration(
        title: title,
        detail: detail,
        icon: icon,
        iconWidget: iconWidget,
        tone: tone,
        confetti: confetti,
        onTap: close,
      ),
    );
    overlay.insert(entry);
    KhatwaOverlays.setFxActive(true);
    timer = Timer(duration, () {
      if (!dismissed) close();
    });
  }

  /// Dismisses the card on screen, if any. No-op when none is showing.
  static void dismiss() {
    _dismissCurrent?.call();
  }

  /// The dismiss callback of the card currently on screen, so [show] and
  /// [dismiss] keep it to a single overlay.
  static VoidCallback? _dismissCurrent;

  @override
  State<KhatwaCelebration> createState() => _KhatwaCelebrationState();
}

class _KhatwaCelebrationState extends State<KhatwaCelebration>
    with SingleTickerProviderStateMixin {
  static const Color _scrim = Color(0xFF05140F);

  /// The prototype's confetti palette, unchanged.
  static const List<Color> _confettiColors = <Color>[
    Color(0xFFC08A2E),
    Color(0xFFE7C26E),
    KhatwaColors.emerald,
    Color(0xFF4CC5A5),
    Colors.white,
  ];

  /// One controller for every phase. The longest phase (the confetti fall) is
  /// the full 1.9s; the rest are intervals of it.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );

  late final List<({double left, double delay, Color color, double turn})>
  _pieces =
      List<({double left, double delay, Color color, double turn})>.generate(
        28,
        (i) {
          final seed = (i * 37 % 100) / 100;
          return (
            left: seed,
            // A third of a second of stagger, in controller units.
            delay: ((i * 13 % 35) / 100) / 1.9,
            color: _confettiColors[i % _confettiColors.length],
            turn: (i * 53 % 180).toDouble(),
          );
        },
      );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion || _effectsOff(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  bool _effectsOff(BuildContext context) {
    try {
      return !ProviderScope.containerOf(
        context,
        listen: false,
      ).read(blurEffectsProvider);
    } on Object {
      return false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// A phase of the one controller, as a 0..1 value.
  double _phase(double beginMs, double endMs) {
    final begin = beginMs / 1900;
    final end = endMs / 1900;
    return ((_controller.value - begin) / (end - begin)).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final track = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final tone = widget.tone.colorFor(isDark);

    final body = AnimatedBuilder(
      animation: _controller,
      // The card's own ground never depends on the animation, so it is built
      // once and handed to the builder as [child]: no per-frame rebuild of the
      // texts, and nothing about it can flash.
      builder: (context, child) {
        final backdrop = _phase(0, 250);
        final springT = Curves.easeOutBack.transform(_phase(0, 400));
        final ring = _phase(0, 650);
        final iconT = _phase(250, 800);
        final iconAlpha = (iconT * 1.6).clamp(0.0, 1.0);
        final iconScale = iconT <= 0.6
            ? 0.3 + 0.88 * iconT / 0.6
            : 1.18 - 0.18 * ((iconT - 0.6) / 0.4);
        final iconTurn = iconT <= 0.6
            ? -14 + 18 * (iconT / 0.6)
            : 4 - 4 * ((iconT - 0.6) / 0.4);

        return Stack(
          children: <Widget>[
            // The scrim fades through its own colour's alpha — a plain rect,
            // never an `Opacity` layer.
            Positioned.fill(
              child: ColoredBox(
                color: _scrim.withValues(alpha: 0.451 * backdrop),
              ),
            ),
            Center(
              child: Transform.translate(
                offset: Offset(0, 18 * (1 - springT)),
                child: Transform.scale(
                  scale: 0.85 + 0.15 * springT,
                  child: RepaintBoundary(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 300),
                      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: Stack(
                        children: <Widget>[
                          if (widget.confetti)
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _ConfettiPainter(
                                  pieces: _pieces,
                                  progress: _controller.value,
                                ),
                              ),
                            ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              SizedBox(
                                width: 78,
                                height: 78,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: <Widget>[
                                    // The track is painted from the very
                                    // first frame, so the box is never empty.
                                    CustomPaint(
                                      size: const Size(78, 78),
                                      painter: _RingPainter(
                                        progress: ring,
                                        trackColor: track,
                                        progressColor: tone,
                                      ),
                                    ),
                                    Transform.rotate(
                                      angle: iconTurn * math.pi / 180,
                                      child: Transform.scale(
                                        scale: iconScale,
                                        child: _icon(iconAlpha, tone),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                widget.title,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 18.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.3,
                                  color: ink,
                                  fontFamily: AppTheme.fontFamily,
                                  // A raw overlay entry has no Material
                                  // ancestor: without this the fallback
                                  // style's yellow double underline leaks.
                                  decoration: TextDecoration.none,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                widget.detail,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.65,
                                  color: muted,
                                  fontFamily: AppTheme.fontFamily,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    return Positioned.fill(
      child: widget.onTap == null
          ? AbsorbPointer(child: body)
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: body,
            ),
    );
  }

  /// The icon inside the ring, faded by its **colour's** alpha. At alpha 0 it
  /// paints nothing visible but still occupies the box, which is what keeps
  /// the ring track the only thing on screen at t=0.
  Widget _icon(double alpha, Color tone) {
    final marked = widget.iconWidget;
    if (marked != null) {
      return marked;
    }
    return Icon(widget.icon, size: 38, color: tone.withValues(alpha: alpha));
  }
}

/// The success ring: a soft track circle with a tone arc that draws itself from
/// the top as [progress] goes 0 → 1. Both colours are painted with their own
/// alpha, so no layer is opened.
class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const double stroke = 5;
    final radius = size.width / 2 - 6;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (progress <= 0) {
      return;
    }
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -1.5708,
      6.28318 * progress,
      false,
      Paint()
        ..color = progressColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.progressColor != progressColor;
}

/// All 28 confetti pieces on **one** canvas: one `CustomPaint`, one clip, and
/// each piece's fade carried by its own colour's alpha. The clip lives inside
/// the painter where it costs nothing, instead of a `ClipRRect` wrapping an
/// animating subtree.
class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter({required this.pieces, required this.progress});

  final List<({double left, double delay, Color color, double turn})> pieces;

  /// The controller's linear 0..1 value.
  final double progress;

  static const Cubic _fallCurve = Cubic(0.2, 0.7, 0.4, 1);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(28)),
      );
    for (final piece in pieces) {
      // HTML confettiFall: 1.5s cubic-bezier(.2,.7,.4,1), 340px fall,
      // rotate 0→560deg, fade 1→0. `delay` staggers the start.
      final local = ((progress - piece.delay) / 0.79).clamp(0.0, 1.0);
      if (local <= 0) {
        continue;
      }
      final eased = _fallCurve.transform(local);
      final alpha = 1 - eased;
      if (alpha <= 0) {
        continue;
      }
      final centre = Offset(piece.left * 300, -12 + eased * 340);
      canvas
        ..save()
        ..translate(centre.dx, centre.dy)
        ..rotate((piece.turn + eased * 560) * math.pi / 180)
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: 8, height: 13),
            const Radius.circular(2),
          ),
          Paint()..color = piece.color.withValues(alpha: alpha),
        )
        ..restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
