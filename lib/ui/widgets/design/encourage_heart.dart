import 'package:khatwa/core/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The heart that pops out of the «شجّعه» button once an encouragement is sent.
///
/// It cannot live inside the button: the moment the server accepts, the button
/// is replaced by its «شجّعته» state, and anything drawn inside it would vanish
/// mid-flight. So the heart is inserted into the [Overlay] as its own entry,
/// rises out of the button, and removes itself when it is done.
///
/// Deliberately cheap: one 26px icon moved by a `Transform` and faded — a small
/// layer for ~3/4 of a second, never a full-screen one, so it costs nothing on
/// a weak device and needs no 「تقليل التأثيرات」 switch.
///
/// The call site keeps its own button (the three places that offer an
/// encouragement are styled differently, and the design is fixed); this only
/// wraps the *press*:
///
/// ```dart
/// Builder(
///   builder: (buttonContext) => TextButton.icon(
///     onPressed: () => unawaited(
///       KhatwaHeart.burst(
///         buttonContext,
///         sent: () => _encourage(member),
///       ),
///     ),
///     ...
///   ),
/// )
/// ```
///
/// The [Builder] matters: the context handed to [burst] must belong to the
/// *button*, or the heart would fly out of the middle of the row instead of out
/// of the button that was pressed.
abstract final class KhatwaHeart {
  const KhatwaHeart._();

  /// How long the little celebration lasts, start to gone.
  static const Duration _duration = Duration(milliseconds: 760);

  /// The heart's box. It is square and slightly larger than the icon so the pop
  /// has room to overshoot without being clipped.
  static const double _box = 44;

  /// Pops a heart out of [context]'s widget.
  ///
  /// When [sent] is given it is called first, and the heart only flies if it
  /// answers `true` — so a nudge the server refused (the twice-a-day limit, a
  /// member who just finished) is never celebrated. [sent] may be omitted where
  /// there is nothing to confirm.
  ///
  /// [context] and the overlay are read *before* [sent] is awaited on purpose:
  /// an accepted nudge swaps the button out, which leaves its context unmounted
  /// and would otherwise leave nothing to draw into and no position to draw at.
  ///
  /// [color] overrides the heart's own rose; normally it is left alone and
  /// [KhatwaColors.heart] or its dark-surface twin is used, read from the
  /// button's theme.
  static Future<void> burst(
    BuildContext context, {
    Future<bool> Function()? sent,
    Color? color,
  }) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final box = context.findRenderObject() as RenderBox?;
    final centre = box != null && box.hasSize && box.attached
        ? box.localToGlobal(box.size.center(Offset.zero))
        : null;
    final heartColor =
        color ??
        (Theme.of(context).brightness == Brightness.dark
            ? KhatwaColors.heartDark
            : KhatwaColors.heart);

    if (sent != null) {
      final accepted = await sent();
      if (!accepted) return;
    }
    if (overlay == null || centre == null) return;

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => Positioned(
        left: centre.dx - _box / 2,
        top: centre.dy - _box / 2,
        width: _box,
        height: _box,
        child: IgnorePointer(
          child: _HeartPop(
            color: heartColor,
            onDone: () {
              if (entry.mounted) entry.remove();
            },
          ),
        ),
      ),
    );
    overlay.insert(entry);
  }
}

/// One heart: a quick overshoot, a slow rise, and a fade as it goes.
class _HeartPop extends StatefulWidget {
  const _HeartPop({required this.color, required this.onDone});

  /// The heart's colour.
  final Color color;

  /// Called once, when the animation has finished.
  final VoidCallback onDone;

  @override
  State<_HeartPop> createState() => _HeartPopState();
}

class _HeartPopState extends State<_HeartPop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: KhatwaHeart._duration,
  );

  /// Springs up past its size, settles, then holds while it fades.
  late final Animation<double> _scale = TweenSequence<double>(
    <TweenSequenceItem<double>>[
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: 0.3,
          end: 1.15,
        ).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 34,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 1.15, end: 1),
        weight: 20,
      ),
      TweenSequenceItem<double>(tween: ConstantTween<double>(1), weight: 46),
    ],
  ).animate(_controller);

  /// Drifts upward the whole time, easing out so it slows as it fades.
  late final Animation<double> _rise = Tween<double>(
    begin: 0,
    end: -44,
  ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_controller);

  /// Solid while it climbs, then gone — nothing is left on screen.
  late final Animation<double> _fade = TweenSequence<double>(
    <TweenSequenceItem<double>>[
      TweenSequenceItem<double>(tween: ConstantTween<double>(1), weight: 58),
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: 1,
          end: 0,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 42,
      ),
    ],
  ).animate(_controller);

  @override
  void initState() {
    super.initState();
    _controller
      ..addStatusListener(_onStatus)
      ..forward();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) widget.onDone();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) => Opacity(
      opacity: _fade.value,
      child: Transform.translate(
        offset: Offset(0, _rise.value),
        child: Transform.scale(scale: _scale.value, child: child),
      ),
    ),
    // Centred in its box so the pop pivots on the icon, not its corner.
    child: Center(
      child: Icon(LucideIcons.heart, size: 26, color: widget.color),
    ),
  );
}
