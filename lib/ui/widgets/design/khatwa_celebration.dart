import 'dart:async';

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The celebration overlay — the HTML `.fx` success popup with the
/// confetti burst, as native Flutter motion.
///
/// It is the app's one "special moment" visual: the create screen shows
/// it when a group is created (inline in its `Stack`, hidden after ~2s),
/// and the group screen shows it when a group finishes a khatmah round
/// (through `show`). The artwork is the prototype's, unchanged:
///
/// * dimmed backdrop fading in (.25s);
/// * a centred card (300px, radius 28) springing in from scale
///   .85 / 18px down (.4s spring);
/// * a 96px ring whose green arc draws itself (.65s) around a 44px
///   icon that pops in at .25s;
/// * 28 gold/emerald/white confetti pieces falling for 1.5s;
/// * title 19px + detail 13.5px muted.
class KhatwaCelebration extends StatefulWidget {
  /// Builds the celebration card. Rendered inline (inside a `Stack`) by
  /// a screen that hides it itself, or placed on an overlay by `show`.
  const KhatwaCelebration({
    super.key,
    required this.title,
    required this.detail,
    this.icon = LucideIcons.users,
    this.iconWidget,
    this.onTap,
  });

  /// The 19px bold title, e.g. «تمّت الختمة».
  final String title;

  /// The 13.5px muted line under the title.
  final String detail;

  /// The 44px icon inside the ring. It defaults to the create screen's own
  /// artwork so that screen is unchanged; a celebration that celebrates
  /// something else passes its own (the khatmah passes a mushaf).
  final IconData icon;

  /// A glyph widget for a moment that has an approved mark of its own which is
  /// not in the icon fonts (the suggestions board passes the Megaphone 02).
  /// When given it replaces [icon] inside the ring.
  final Widget? iconWidget;

  /// When given, tapping the overlay dismisses it. When null the
  /// overlay only absorbs pointers, which is how the create screen uses
  /// it (its own timer hides the card once it has played).
  final VoidCallback? onTap;

  /// Shows [KhatwaCelebration] as an overlay: one at a time (anything
  /// already showing is dismissed first), tap anywhere to dismiss, and
  /// an auto-hide after [duration].
  ///
  /// Modelled on the success overlay's `show`: the flag keeps a delayed
  /// auto-hide from removing an entry a tap already removed, and the
  /// timer is cancelled on dismiss so no timer outlives the overlay.
  static void show(
    BuildContext context, {
    required String title,
    required String detail,
    IconData icon = LucideIcons.users,
    Widget? iconWidget,
    Duration duration = const Duration(milliseconds: 2000),
  }) {
    final overlay = Overlay.of(context);
    // One celebration at a time: dismiss whatever is showing first.
    dismiss();
    var dismissed = false;
    late OverlayEntry entry;
    Timer? timer;
    void close() {
      if (dismissed) return;
      dismissed = true;
      timer?.cancel();
      if (_dismissCurrent == close) _dismissCurrent = null;
      if (entry.mounted) entry.remove();
    }

    _dismissCurrent = close;
    entry = OverlayEntry(
      builder: (context) => KhatwaCelebration(
        title: title,
        detail: detail,
        icon: icon,
        iconWidget: iconWidget,
        onTap: close,
      ),
    );
    overlay.insert(entry);
    timer = Timer(duration, () {
      if (!dismissed) close();
    });
  }

  /// Dismisses the celebration on screen, if any. No-op when none is
  /// showing.
  static void dismiss() {
    _dismissCurrent?.call();
  }

  /// The dismiss callback of the celebration currently on screen, so
  /// [show] and [dismiss] can keep it to a single overlay.
  static VoidCallback? _dismissCurrent;

  @override
  State<KhatwaCelebration> createState() => _KhatwaCelebrationState();
}

class _KhatwaCelebrationState extends State<KhatwaCelebration>
    with SingleTickerProviderStateMixin {
  static const List<Color> _confettiColors = <Color>[
    Color(0xFFC08A2E),
    Color(0xFFE7C26E),
    Color(0xFF0E5A4F),
    Color(0xFF4CC5A5),
    Colors.white,
  ];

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
            delay: ((i * 13 % 35) / 100) / 1.9,
            color: _confettiColors[i % _confettiColors.length],
            turn: (i * 53 % 180).toDouble(),
          );
        },
      );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final track = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final body = TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      builder: (context, fade, child) {
        return Opacity(opacity: fade, child: child);
      },
      // HTML `.fx`: ONE scrim layer — `rgba(5,20,15,.45)`, and no
      // blur (a full-screen BackdropFilter forces a saveLayer every
      // frame). The scrim is the inner Container's colour.
      child: Container(
        alignment: Alignment.center,
        child: RepaintBoundary(
          child: Container(
            color: const Color(0x7305140F),
            alignment: Alignment.center,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 400),
              curve: const Cubic(0.34, 1.4, 0.64, 1),
              builder: (context, t, child) {
                return Transform.translate(
                  offset: Offset(0, 18 * (1 - t)),
                  child: Transform.scale(scale: 0.85 + 0.15 * t, child: child),
                );
              },
              child: Container(
                width: 300,
                padding: const EdgeInsets.fromLTRB(26, 30, 26, 24),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: AnimatedBuilder(
                          animation: _controller,
                          builder: (context, child) {
                            return Stack(
                              children: <Widget>[
                                for (final piece in _pieces)
                                  _CelebrationConfettiPiece(
                                    progress:
                                        ((_controller.value - piece.delay) /
                                                0.79)
                                            .clamp(0.0, 1.0),
                                    left: piece.left,
                                    color: piece.color,
                                    turn: piece.turn,
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SizedBox(
                          width: 96,
                          height: 96,
                          child: Stack(
                            alignment: Alignment.center,
                            children: <Widget>[
                              TweenAnimationBuilder<double>(
                                tween: Tween<double>(begin: 0, end: 1),
                                duration: const Duration(milliseconds: 650),
                                curve: const Cubic(0.16, 1, 0.3, 1),
                                builder: (context, progress, child) {
                                  return CustomPaint(
                                    size: const Size(96, 96),
                                    painter: _CelebrationRingPainter(
                                      progress: progress,
                                      trackColor: track,
                                      progressColor: KhatwaColors.success,
                                    ),
                                  );
                                },
                              ),
                              TweenAnimationBuilder<double>(
                                tween: Tween<double>(begin: 0, end: 1),
                                duration: const Duration(milliseconds: 800),
                                builder: (context, t, child) {
                                  // HTML fxIconPop (.55s, .25s delay):
                                  // 0%: scale .3, rotate -14°, opacity 0;
                                  // 60%: scale 1.18, rotate 4°, opacity 1;
                                  // 100%: scale 1, rotate 0°.
                                  final delayed = ((t * 800 - 250) / 550).clamp(
                                    0.0,
                                    1.0,
                                  );
                                  final double scale;
                                  final double rotation;
                                  final double opacity;
                                  if (delayed <= 0.6) {
                                    final q = Curves.easeOut.transform(
                                      delayed / 0.6,
                                    );
                                    scale = 0.3 + 0.88 * q;
                                    rotation = (-14 + 18 * q) * 3.14159 / 180;
                                    opacity = q;
                                  } else {
                                    final q = Curves.easeInOut.transform(
                                      (delayed - 0.6) / 0.4,
                                    );
                                    scale = 1.18 - 0.18 * q;
                                    rotation = (4 - 4 * q) * 3.14159 / 180;
                                    opacity = 1;
                                  }
                                  return Opacity(
                                    opacity: opacity,
                                    child: Transform.rotate(
                                      angle: rotation,
                                      child: Transform.scale(
                                        scale: scale,
                                        child: child,
                                      ),
                                    ),
                                  );
                                },
                                child:
                                    widget.iconWidget ??
                                    Icon(
                                      widget.icon,
                                      size: 44,
                                      color: isDark
                                          ? KhatwaColors.successBright
                                          : KhatwaColors.success,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          widget.title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            fontFamily: AppTheme.fontFamily,
                            // `show` puts this card on a raw overlay entry,
                            // where there is no Material ancestor: without
                            // this the fallback style's yellow double
                            // underline leaks under both lines (the owner
                            // saw exactly that under the suggestion's
                            // "sent" confirmation).
                            decoration: TextDecoration.none,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          widget.detail,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.8,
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
}

class _CelebrationConfettiPiece extends StatelessWidget {
  const _CelebrationConfettiPiece({
    required this.progress,
    required this.left,
    required this.color,
    required this.turn,
  });

  final double progress;
  final double left;
  final Color color;
  final double turn;

  static const Cubic _fallCurve = Cubic(0.2, 0.7, 0.4, 1);

  @override
  Widget build(BuildContext context) {
    // HTML confettiFall: 1.5s cubic-bezier(.2,.7,.4,1), 340px fall,
    // rotate 0→560deg, fade 1→0. [progress] is the linear 0..1
    // fall progress; [turn] is the piece's random starting angle.
    final eased = _fallCurve.transform(progress);
    return Positioned(
      left: left * 300,
      top: -12 + eased * 340,
      child: Opacity(
        opacity: 1 - eased,
        child: Transform.rotate(
          angle: (turn + eased * 560) * 3.14159 / 180,
          child: Container(
            width: 8,
            height: 13,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}

/// The success ring: a soft track circle with a green arc that
/// draws itself from the top as [progress] goes 0 → 1.
class _CelebrationRingPainter extends CustomPainter {
  _CelebrationRingPainter({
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
    const double stroke = 6;
    canvas
      ..drawCircle(
        center,
        42,
        Paint()
          ..color = trackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      )
      ..drawArc(
        Rect.fromCircle(center: center, radius: 42),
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
  bool shouldRepaint(_CelebrationRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
