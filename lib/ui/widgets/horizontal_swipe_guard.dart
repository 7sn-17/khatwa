import 'package:material_ui/material_ui.dart';

/// A scope the tab pager puts around its pages so an inner horizontal scroller
/// can temporarily take the tab swipe out of the gesture arena.
class KhatwaHorizontalSwipeScope extends InheritedWidget {
  /// Creates the scope.
  const KhatwaHorizontalSwipeScope({
    required this.onBlockChanged,
    required super.child,
    super.key,
  });

  /// Called with `true` while a pointer is down inside a guarded horizontal
  /// scroller, and `false` once that gesture has ended.
  final ValueChanged<bool> onBlockChanged;

  /// The nearest scope, or null when the widget is not inside a tab pager.
  static KhatwaHorizontalSwipeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KhatwaHorizontalSwipeScope>();

  @override
  bool updateShouldNotify(KhatwaHorizontalSwipeScope oldWidget) =>
      oldWidget.onBlockChanged != onBlockChanged;
}

/// Claims every horizontal gesture that starts in [child] (and its padding)
/// for itself, so a horizontal scroller inside a swipeable tab cannot turn the
/// page instead of scrolling.
///
/// The inner scrollable still receives the gesture and scrolls normally; this
/// guard only tells the surrounding tab pager to hold its pages still while the
/// pointer is down. Its opaque hit area also enlarges the safe zone around a
/// compact chip row.
class KhatwaHorizontalSwipeGuard extends StatefulWidget {
  /// Creates the guard.
  const KhatwaHorizontalSwipeGuard({
    required this.child,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  /// The horizontal scroller (or the row containing it).
  final Widget child;

  /// Extra hit-area around [child]. It takes layout space, so keep it modest.
  final EdgeInsetsGeometry padding;

  @override
  State<KhatwaHorizontalSwipeGuard> createState() =>
      _KhatwaHorizontalSwipeGuardState();
}

class _KhatwaHorizontalSwipeGuardState
    extends State<KhatwaHorizontalSwipeGuard> {
  final Set<int> _pointers = <int>{};
  KhatwaHorizontalSwipeScope? _scope;
  bool _reported = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = KhatwaHorizontalSwipeScope.maybeOf(context);
  }

  void _onDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_reported || _scope == null) return;
    _reported = true;
    _scope!.onBlockChanged(true);
  }

  void _onEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.isNotEmpty || !_reported) return;
    _reported = false;
    _scope?.onBlockChanged(false);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerUp: _onEnd,
      onPointerCancel: _onEnd,
      child: Padding(padding: widget.padding, child: widget.child),
    );
  }
}
