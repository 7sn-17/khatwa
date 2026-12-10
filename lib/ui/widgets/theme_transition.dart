import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Cross-fades the whole app when the day/night theme changes.
///
/// Flutter's own theme animation lerps `ThemeData`, but screens that read
/// `Theme.of(context).brightness` and then pick hardcoded `KhatwaColors`
/// flip at the animation's halfway point. Their colours snap mid-fade while
/// themed surfaces are still blending — the visible flash the owner
/// reported. Rather than migrate every colour call site, this widget freezes
/// the OUTGOING theme to an image, swaps the app to the new theme in one
/// frame, then fades that frozen image away on top: a single whole-app
/// cross-fade in which no colour can snap.
///
/// If the freeze cannot be taken, the theme switches instantly, so the
/// transition can never block a screen or crash the app.
class ThemeTransition extends StatefulWidget {
  /// Creates a theme cross-fade around [builder].
  const ThemeTransition({required this.mode, required this.builder, super.key});

  /// The requested theme mode; a change starts a cross-fade.
  final ThemeMode mode;

  /// Builds the app under the captured repaint boundary.
  ///
  /// Attach `repaintKey` to a `RepaintBoundary` that wraps the whole app and
  /// pass `mode` to the app's theme. That `mode` is the one that should
  /// currently be painted, i.e. the OLD mode while a fade runs.
  final Widget Function(GlobalKey repaintKey, ThemeMode mode) builder;

  @override
  State<ThemeTransition> createState() => _ThemeTransitionState();
}

class _ThemeTransitionState extends State<ThemeTransition>
    with SingleTickerProviderStateMixin {
  /// The mode currently painted (the previous one while a fade runs).
  late ThemeMode _shown = widget.mode;

  /// Key of the boundary captured for the frozen snapshot.
  final GlobalKey _key = GlobalKey();

  /// The previous theme frozen to an image, faded out on top.
  ui.Image? _frozen;

  /// Runs the frozen image's fade, from 1 back to 0.
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: 1,
  );

  /// Guards async captures so a stale one can never paint.
  int _token = 0;

  @override
  void didUpdateWidget(ThemeTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mode != _shown) {
      _token++;
      unawaited(_capture(_token));
    }
  }

  /// Snapshots the boundary, or null when it cannot be taken right now.
  Future<ui.Image?> _snapshot() async {
    final boundary =
        _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || boundary.debugNeedsPaint) {
      return null;
    }
    try {
      return await boundary.toImage(pixelRatio: 1);
    } on Object catch (_) {
      return null;
    }
  }

  /// Freezes the current frame, then fades it away over the new theme.
  Future<void> _capture(int token) async {
    final image = await _snapshot();
    if (image == null) {
      _swapNow();
      return;
    }
    if (!mounted || token != _token) {
      image.dispose();
      return;
    }
    setState(() {
      _frozen?.dispose();
      _frozen = image;
      _shown = widget.mode;
    });
    _fade.value = 1;
    await _fade.reverse();
    if (!mounted || token != _token) {
      return;
    }
    setState(() {
      _frozen?.dispose();
      _frozen = null;
    });
  }

  /// Switches to the requested mode right away, with no snapshot.
  void _swapNow() {
    if (mounted) {
      setState(() => _shown = widget.mode);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    _frozen?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.builder(_key, _shown),
        if (_frozen != null)
          Positioned.fill(
            child: IgnorePointer(
              child: FadeTransition(
                opacity: _fade,
                child: RawImage(
                  image: _frozen,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.low,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
