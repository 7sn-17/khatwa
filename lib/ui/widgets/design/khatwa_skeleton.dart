import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A shimmering placeholder drawn at the **exact size and radius** of the real
/// content it stands in for.
///
/// This is the whole reason it takes raw dimensions instead of a shape name: a
/// skeleton that is 4px shorter than the widget it replaces makes the layout
/// jump the moment the data lands, which is the flash the loading engine exists
/// to remove. Call sites pass the same `height` and radius the real widget
/// uses, and the swap is invisible.
///
/// The sweep is made of the theme's own soft tint (no second palette, so day
/// and night both read right), and it degrades to a flat fill when the phone
/// asks for reduced motion — the same rule the onboarding slides follow.
///
/// It is wrapped in a [RepaintBoundary] on purpose: the sweep repaints on every
/// frame, and nothing outside it changes.
class KhatwaSkeleton extends StatefulWidget {
  /// A rounded box: [width] × [height], [radius] defaulting to the card radius.
  const KhatwaSkeleton({
    required this.width,
    required this.height,
    this.radius,
    super.key,
  });

  /// A circle of [size] diameter — an avatar or a dot.
  const KhatwaSkeleton.circle({required double size, super.key})
    : width = size,
      height = size,
      radius = KhatwaRadii.pill;

  /// One line of text: [width] × [height] (12 by default), pill-radiused.
  const KhatwaSkeleton.line({required this.width, this.height = 12, super.key})
    : radius = KhatwaRadii.pill;

  /// Design width, in `.w` units.
  final double width;

  /// Design height, in `.h` units.
  final double height;

  /// Corner radius, in `.r` units. Defaults to [KhatwaRadii.card].
  final double? radius;

  @override
  State<KhatwaSkeleton> createState() => _KhatwaSkeletonState();
}

class _KhatwaSkeletonState extends State<KhatwaSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep.stop();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final base = t.soft;
    // Day: the card tint is lighter than the soft tint; night: the hairline is
    // lighter than the card. Either way the sheen reads without a new colour.
    final sheen = t.isDark ? t.line : t.card;
    final box = Container(
      width: widget.width.w,
      height: widget.height.h,
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(
          (widget.radius ?? KhatwaRadii.card).r,
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      return RepaintBoundary(child: box);
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _sweep,
        builder: (context, child) {
          // The band travels from fully off one edge to fully off the other.
          final slide = _sweep.value * 2 - 1;
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (rect) => LinearGradient(
              begin: Alignment(slide - 1, 0),
              end: Alignment(slide + 1, 0),
              colors: <Color>[base, sheen, base],
              stops: const <double>[0.15, 0.5, 0.85],
            ).createShader(rect),
            child: child,
          );
        },
        child: box,
      ),
    );
  }
}
