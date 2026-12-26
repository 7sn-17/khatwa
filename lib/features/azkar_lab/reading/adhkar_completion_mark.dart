import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Small soft-gold check badge, shown only when an item is completed.
///
/// The badge pops in with an ease-out-back scale while the check itself draws
/// along its path. It is a single painter driven by one controller: no
/// per-frame layers, only a transform and two canvas strokes.
class AdhkarCompletionMark extends StatefulWidget {
  const AdhkarCompletionMark({
    super.key,
    required this.palette,
    required this.visible,
  });

  final AdhkarPalette palette;
  final bool visible;

  @override
  State<AdhkarCompletionMark> createState() => _AdhkarCompletionMarkState();
}

class _AdhkarCompletionMarkState extends State<AdhkarCompletionMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  @override
  void initState() {
    super.initState();
    if (widget.visible) _controller.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.visible &&
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false)) {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(AdhkarCompletionMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && !oldWidget.visible) {
      if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    } else if (!widget.visible && oldWidget.visible) {
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) {
      return const SizedBox(key: ValueKey('pending'), width: 32, height: 32);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final pop = Curves.easeOutBack.transform(t);
        return Transform.scale(
          scale: 0.45 + 0.55 * pop,
          child: RepaintBoundary(
            child: SizedBox(
              key: const ValueKey('done'),
              width: 32,
              height: 32,
              child: CustomPaint(
                painter: _CompletionMarkPainter(
                  progress: t,
                  palette: widget.palette,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CompletionMarkPainter extends CustomPainter {
  const _CompletionMarkPainter({required this.progress, required this.palette});

  final double progress;
  final AdhkarPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    canvas
      ..drawCircle(center, 16, Paint()..color = palette.checkFill)
      ..drawCircle(
        center,
        16,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = palette.gold,
      );

    final checkProgress = Curves.easeOutCubic.transform(
      ((progress - 0.15) / 0.85).clamp(0.0, 1.0),
    );
    if (checkProgress <= 0) return;
    final path = Path()
      ..moveTo(size.width * 0.29, size.height * 0.53)
      ..lineTo(size.width * 0.44, size.height * 0.68)
      ..lineTo(size.width * 0.72, size.height * 0.35);
    final metric = path.computeMetrics().first;
    final drawn = metric.extractPath(0, metric.length * checkProgress);
    canvas.drawPath(
      drawn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = palette.checkIcon,
    );
  }

  @override
  bool shouldRepaint(_CompletionMarkPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.palette != palette;
}
