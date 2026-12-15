import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/media/image_urls.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The app's one full-screen image viewer.
///
/// Every picture a member can tap — a member's photo, a group's picture, an
/// illustration — opens here, so zoom, closing and the loading state behave the
/// same everywhere. **Mushaf pages are the exception and always will be**: they
/// belong to the reader (`lib/features/mushaf/`), which has its own gestures
/// and its own idea of what a page is. Never route a page image through this.
///
/// The backdrop is the **route's** barrier: it is opaque, it is what a tap
/// closes the viewer with, and nothing painted inside the page can swallow that
/// tap (AGENTS.md). There is no `BackdropFilter` anywhere in it.
Future<void> showAppImageViewer(
  BuildContext context, {
  required String? url,
  required String name,
  String? heroTag,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  barrierColor: const Color(0xF2000000),
  pageBuilder: (context, animation, secondary) =>
      AppImageViewer(url: url, name: name, heroTag: heroTag),
);

/// The viewer itself: the picture, and its four ways out — the X, the backdrop,
/// a downward pull at natural size, and the system's own back.
class AppImageViewer extends StatefulWidget {
  /// Creates a viewer.
  const AppImageViewer({
    required this.url,
    required this.name,
    this.heroTag,
    super.key,
  });

  /// The remote picture, or null for a member with none — the initial shows.
  final String? url;

  /// The name the fallback initial comes from.
  final String name;

  /// The tag the caller's thumbnail flies from, when it has one.
  final String? heroTag;

  @override
  State<AppImageViewer> createState() => _AppImageViewerState();
}

class _AppImageViewerState extends State<AppImageViewer>
    with SingleTickerProviderStateMixin {
  final TransformationController _transform = TransformationController();
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  Animation<Matrix4>? _tween;

  /// How far the picture has been pulled down, for the swipe-to-close.
  double _pull = 0;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      final tween = _tween;
      if (tween != null) _transform.value = tween.value;
    });
  }

  @override
  void dispose() {
    _transform.dispose();
    _settle.dispose();
    super.dispose();
  }

  /// The current zoom, which the swipe-to-close and the reset both need.
  double get _scale => _transform.value.getMaxScaleOnAxis();

  /// Whether the picture is at its natural size. Only there does a downward
  /// drag belong to closing: at any zoom it belongs to the picture.
  bool get _atRest => _scale <= 1.01;

  void _animateTo(Matrix4 target) {
    _tween = Matrix4Tween(
      begin: _transform.value,
      end: target,
    ).animate(CurvedAnimation(parent: _settle, curve: Curves.easeOutCubic));
    _settle.forward(from: 0);
  }

  /// Double tap: in at the point touched, or straight back to natural size.
  void _toggleZoom(TapDownDetails details) {
    if (!_atRest) {
      _animateTo(Matrix4.identity());
      return;
    }
    const scale = 2.4;
    final at = details.localPosition;
    _animateTo(
      Matrix4.identity()
        ..setEntry(0, 0, scale)
        ..setEntry(1, 1, scale)
        ..setEntry(0, 3, -at.dx * (scale - 1))
        ..setEntry(1, 3, -at.dy * (scale - 1)),
    );
  }

  void _dragUpdate(DragUpdateDetails details) {
    if (!_atRest || details.delta.dy <= 0) return;
    setState(() => _pull += details.delta.dy);
  }

  void _dragEnd(DragEndDetails details) {
    if (_pull > 90) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _pull = 0);
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final url = widget.url;
    final picture = url == null
        ? _Initial(name: widget.name)
        : KhatwaImage(
            // The **full** rendition, not the avatar's 240px one: this is the
            // screen where the photo is the whole point, and a small source
            // here is exactly the «small, square, poor quality» the owner
            // reported (2026-12-16). ImageKit answers 1600px wide (sharp on any
            // phone at 3×); any other host is asked for the original.
            url: ImageUrls.sized(url, width: 1600)!,
            fit: BoxFit.contain,
            placeholder: Center(child: KhatwaSpinner(color: t.pri)),
            // A picture that will not load says so, with a way to try again —
            // never a blank page that reads as "nothing here".
            errorWidget: _Broken(onRetry: () => setState(() {})),
          );
    final heroed = widget.heroTag == null
        ? picture
        : Hero(tag: widget.heroTag!, child: picture);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: <Widget>[
          // The picture follows the finger while it is pulled down, so the
          // gesture is visible rather than a silent pause before closing.
          Transform.translate(
            offset: Offset(0, _pull),
            child: GestureDetector(
              onDoubleTapDown: _toggleZoom,
              onDoubleTap: () {},
              onVerticalDragUpdate: _dragUpdate,
              onVerticalDragEnd: _dragEnd,
              child: InteractiveViewer(
                transformationController: _transform,
                minScale: 1,
                maxScale: 4,
                child: Center(child: SizedBox.expand(child: heroed)),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: EdgeInsets.all(10.w),
                child: Material(
                  color: t.soft.withValues(alpha: 0.55),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(Lu.x, size: 22.w, color: t.ink),
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The no-photo state: the member's initial, large, exactly as their avatar
/// falls back — so the viewer never shows an empty black page.
class _Initial extends StatelessWidget {
  const _Initial({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final trimmed = name.trim();
    final letter = trimmed.isEmpty
        ? '؟'
        : String.fromCharCode(trimmed.runes.first);
    return Center(
      child: Container(
        width: 190.w,
        height: 190.w,
        decoration: BoxDecoration(color: t.soft, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Text(
          letter,
          style: TextStyle(
            fontSize: 84.w,
            fontWeight: FontWeight.w700,
            color: t.pri,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// A picture that would not load: one sentence and a retry, never a blank.
class _Broken extends StatelessWidget {
  const _Broken({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Lu.circleAlert, size: 46.w, color: t.muted),
          SizedBox(height: 10.h),
          Text(l10n.imageLoadFailed, style: KhatwaText.body(t.muted)),
          SizedBox(height: 12.h),
          KhatwaButton(
            label: l10n.retry,
            kind: KhatwaButtonKind.soft,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
