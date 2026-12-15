import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/effects_controller.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_megaphone.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a small, non-dismissible progress card and returns a function that
/// closes it.
///
/// For an action that must wait for the server but has no control left on
/// screen — a menu item that already closed, a confirmation that already
/// answered. The user still has to see that work is happening, and must not be
/// able to repeat the action while it does. The dim lives on the route barrier
/// (never inside the page: a full-screen box would swallow the outside tap).
void Function() showKhatwaBusy(BuildContext context, String message) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  var closed = false;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: isDark ? const Color(0x9905140F) : const Color(0x5905140F),
    builder: (_) => PopScope(
      canPop: false,
      // A dialog page that draws no `Material` hands every `Text` the app's
      // *error* style — Flutter's `WidgetsApp._errorTextStyle`, a yellow
      // **double underline** — which is the «two yellow lines under the text»
      // the owner saw under «جارٍ المغادرة…» (2026-12-12). The transparency
      // Material gives the page a real default text style and paints nothing.
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 48),
            // A bounded card: the message is Arabic and can be long, so it
            // gets a real width to wrap inside, capped at two lines with an
            // ellipsis. Without this the min-size Row fed the message an
            // unbounded width and Flutter painted overflow stripes under the
            // text.
            constraints: const BoxConstraints(maxWidth: 300),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
            decoration: BoxDecoration(
              color: isDark ? KhatwaColors.darkCard : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
              ),
            ),
            child: KhatwaDialogBody(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  KhatwaSpinner(
                    color: isDark
                        ? KhatwaColors.emeraldDark
                        : KhatwaColors.emerald,
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Text(
                      message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? KhatwaColors.darkInk
                            : KhatwaColors.lightInk,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return () {
    if (closed) return;
    closed = true;
    if (navigator.canPop()) navigator.pop();
  };
}

/// Bottom navigation — an EXACT copy of the wave test space
/// `shryt-tnql-khtw-lmwj` (its HTML/CSS/JS, read from the exported
/// space), implemented natively in Flutter. The previous shape-7
/// bar (48px corner radius, 46px solid circle, 480ms tween, dome
/// painted above the bar) is DELETED — no trace of it remains.
///
/// Wave-space geometry (absolute px, bar width min(430, 100%)):
/// * Bar: 118px tall, bottom-anchored and connected at the bottom
///   (the safe-area inset is padding BELOW the 118px, inside the
///   widget), full width, no side margins, no floating pill, no
///   drop-shadow filter (the path is redrawn every frame while
///   travelling, and a filter would force a full repaint each
///   frame — the 1px border stroke alone keeps the edge defined).
///   The bar's top edge IS the wave: it runs at y=42 (`BASE`),
///   rising into a dome peaking at y=14 (`BASE - AMP`, AMP=28)
///   with half-width 56px around the floating circle, so the bar
///   opens a wave for the icon and carries it across. Top corners
///   28px radius; near the screen edges the wave itself forms the
///   corner, so the top line never doubles back on itself.
/// * Icons sit centred in the bar body: padding-top 60px, icon
///   26px, gap 5px, label 12.5px w600. The active tab's icon fades
///   and rises into the circle (opacity 0, translateY(-15px),
///   scale .6); the active label is w700, scaled 1.07.
/// * Floating circle: 54px, centre y=54 (so it sits a little
///   deeper in the bar, top at 27px), gradient 150deg
///   `#12685A → #0A453C` (dark `#146B5C → #0A453C`), white icon
///   27px stroke 1.8, NO shadow — the wave space has a soft
///   `0 7px 16px` shadow, but the user ordered it deleted.
///   No pulse ring — the user had it removed.
/// * Colours are the wave space's app palette: bar `#ffffff`
///   light / `#14211D` dark, top border `#E0E8E4` / `#22352E`,
///   inactive muted `#66766F` / `#93A79D`, active label pri
///   `#0E5A4F` / `#45B08F`.
/// * Animation — the wave space's critically damped spring,
///   integrated with the real frame time in ≤4ms substeps:
///   stiffness 175, damping `2·√175·0.96` (just shy of critical,
///   no visible overshoot). Tapping another tab mid-flight
///   retargets the spring with its velocity intact — never a jerk
///   or a restart. While travelling the wave lags behind the
///   circle (trail ±16px from `vx·0.03`), relaxes lower and wider
///   (`AMP·(1−0.18·deform)`, `HALF+10·deform`), stretches on its
///   trailing side (`lean = trail·0.7`), and the circle lifts
///   4px and stretches (`scaleX 1+0.09·deform`,
///   `scaleY 1−0.05·deform`). The icon inside the circle changes the
///   instant a tab is pressed — it always shows the tab you chose, never
///   the one you came from. Everything is transform/opacity only, on the
///   compositor — 60fps.
///
/// The red dot on the Today tab is kept (app behaviour from the
/// main prototype): it marks groups with members who have not
/// finished yet.
class KhatwaBottomNav extends StatefulWidget {
  const KhatwaBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.labels,
    this.todayDotVisible = false,
    this.dragFraction,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;

  /// Where a finger has dragged the tab pages, as the pager's fractional page
  /// (1.4 = 40 % of the way from tab 1 to tab 2); `null` while no finger owns
  /// them.
  ///
  /// While it is set the circle is **placed** at that position instead of
  /// springing to a tab, so the bar and the pages move as one thing under the
  /// finger. The moment it clears, the spring takes over from exactly where the
  /// circle already is and settles on [currentIndex] — which is why lifting a
  /// finger mid-swipe never leaves the circle stranded between two tabs.
  final ValueNotifier<double?>? dragFraction;

  /// Labels in tab order: today, mushaf, my groups, ranking.
  final List<String> labels;

  /// Red dot on the Today tab while any group still has members
  /// who have not finished (HTML `#todayDot`).
  final bool todayDotVisible;

  /// The bar's own surface colour (the wave space's palette). The app's
  /// system-bar overlay reads these so the Android gesture strip matches the
  /// bar exactly — see the builder in `lib/app.dart`. Never hardcode the bar
  /// colour anywhere else.
  static const Color lightSurface = Colors.white;
  static const Color darkSurface = Color(0xFF14211D);

  @override
  State<KhatwaBottomNav> createState() => _KhatwaBottomNavState();
}

class _KhatwaBottomNavState extends State<KhatwaBottomNav>
    with SingleTickerProviderStateMixin {
  // --- Wave-space constants (px) ---
  static const double _barHeight = 118;
  static const double _amp = 28; // how high the wave rises
  static const double _half = 56; // half width of the wave
  static const double _circleSize = 54;
  static const double _circleCy = 54; // circle centre y

  // Critically damped spring (wave space: STIFF 175, DAMP
  // 2·√175·0.96).
  static const double _stiffness = 175;
  static final double _damping = 2 * math.sqrt(_stiffness) * 0.96;

  Ticker? _ticker;
  Duration? _lastTick;

  double _cx = 0; // current circle centre x (px)
  double _vx = 0; // circle velocity px/s, kept across retargets
  double _targetX = 0;
  double _trail = 0; // smoothed wave lag behind the circle, px
  double _deform = 0; // smoothed 0..1 speed factor
  double _tabWidth = 0;
  double _barWidth = 0;
  bool _isRtl = false;

  int _circleIconIndex = 0;

  int? _pressedIndex;

  /// Notifies the per-frame builders (the wave painter, the tab row and the
  /// floating circle) without rebuilding the whole nav. The spring tick mutates
  /// the fields above and bumps this counter; only the pieces that read it
  /// repaint, so the bar stays at 60fps instead of rebuilding every tab.
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _circleIconIndex = widget.currentIndex;
    widget.dragFraction?.addListener(_onFingerPage);
  }

  @override
  void didUpdateWidget(KhatwaBottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dragFraction != oldWidget.dragFraction) {
      oldWidget.dragFraction?.removeListener(_onFingerPage);
      widget.dragFraction?.addListener(_onFingerPage);
    }
    if (widget.dragFraction?.value != null) {
      // A finger owns the circle: it is placed, not sprung, so all that may
      // change here is the icon it carries.
      _setCircleIcon(widget.currentIndex);
      return;
    }
    if (widget.currentIndex != oldWidget.currentIndex) {
      _moveTo(widget.currentIndex);
    }
  }

  @override
  void dispose() {
    widget.dragFraction?.removeListener(_onFingerPage);
    _ticker?.dispose();
    _frame.dispose();
    super.dispose();
  }

  /// The finger dragging the tab pages moved: place the circle exactly where
  /// they are, with no spring — the member's finger *is* the motion. The wave's
  /// trail and deformation are left to the ticker, which calms them and stops.
  void _onFingerPage() {
    final fraction = widget.dragFraction?.value;
    if (fraction == null) {
      // The finger let go and the pages settled: the spring takes over from
      // where the circle already is and lands on the tab they landed on.
      _moveTo(widget.currentIndex);
      return;
    }
    if (_tabWidth == 0) return;
    final x = _centreOfFraction(fraction);
    _targetX = x;
    _cx = x;
    _vx = 0;
    _setCircleIcon(fraction.round().clamp(0, widget.labels.length - 1));
    // Repaint this frame (the ticker's first tick has no elapsed time), then
    // let it fade the wave out.
    _frame.value++;
    _startTicker();
  }

  // In RTL (the app is Arabic) tab 0 (Today) sits at the RIGHT:
  // its centre is mirrored from the LTR position.
  double _centreOf(int i) => _centreOfFraction(i.toDouble());

  /// The same geometry for a fractional tab index — a finger dragging the pages
  /// is at 1.4, not 1 or 2.
  double _centreOfFraction(double i) =>
      _isRtl ? _barWidth - (i + 0.5) * _tabWidth : (i + 0.5) * _tabWidth;

  void _startTicker() {
    _ticker ??= createTicker(_tick);
    if (!_ticker!.isActive) {
      _lastTick = null;
      _ticker!.start();
    }
  }

  void _stopTicker() {
    _ticker?.stop();
    _lastTick = null;
  }

  void _settle() {
    _trail = 0;
    _deform = 0;
    _vx = 0;
    _cx = _targetX;
  }

  void _moveTo(int i) {
    if (_tabWidth == 0) return;
    final to = _centreOf(i);
    _targetX = to;
    // The circle takes the DESTINATION tab's icon the moment the tap lands,
    // before it starts travelling. It used to swap only at 42% of the
    // journey, so the previous tab's icon rode along inside the circle —
    // "the Home icon is still there". The circle now always carries the icon
    // of the tab that was pressed.
    _setCircleIcon(i);
    if ((to - _cx).abs() < 1) {
      _stopTicker();
      _settle();
      return;
    }
    _startTicker();
  }

  void _setCircleIcon(int i) {
    if (_circleIconIndex == i) return;
    _circleIconIndex = i;
    _frame.value++;
  }

  void _tick(Duration elapsed) {
    final last = _lastTick ?? elapsed;
    _lastTick = elapsed;
    var dt = (elapsed - last).inMicroseconds / 1000000;
    if (dt <= 0) return;
    dt = dt.clamp(0.0, 0.05);
    // Spring integration in ≤4ms substeps (wave space `frame`).
    final int steps = math.max(1, (dt / 0.004).ceil());
    final h = dt / steps;
    for (var k = 0; k < steps; k++) {
      _vx += (_stiffness * (_targetX - _cx) - _damping * _vx) * h;
      _cx += _vx * h;
    }
    // Wave lag and circle stretch follow the speed, exponentially
    // smoothed so they ease in and out instead of tracking raw
    // velocity frame by frame.
    final a = 1 - math.exp(-dt * 16);
    final double wantTrail = math.max(-16, math.min(16, _vx * 0.03));
    _trail += (wantTrail - _trail) * a;
    final double wantDeform = math.min(_vx.abs() / 1050, 1);
    _deform += (wantDeform - _deform) * a;

    if ((_targetX - _cx).abs() < 0.05 &&
        _vx.abs() < 4 &&
        _trail.abs() < 0.05 &&
        _deform < 0.01) {
      _settle();
      _stopTicker();
    }
    _frame.value++;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Wave-space palette (exact values from the space).
    final barColor = isDark
        ? KhatwaBottomNav.darkSurface
        : KhatwaBottomNav.lightSurface;
    final lineColor = isDark
        ? const Color(0xFF22352E)
        : const Color(0xFFE0E8E4);
    final inactiveColor = isDark
        ? const Color(0xFF93A79D)
        : const Color(0xFF66766F);
    final activeLabelColor = isDark
        ? const Color(0xFF45B08F)
        : KhatwaColors.emerald;

    return LayoutBuilder(
      builder: (context, constraints) {
        _isRtl = Directionality.of(context) == TextDirection.rtl;
        final tabWidth = constraints.maxWidth / 4;
        // First layout (or a resize): the wave space's `layout()`
        // cancels any running animation and re-settles on the
        // active tab.
        if (_tabWidth != tabWidth || _barWidth != constraints.maxWidth) {
          _barWidth = constraints.maxWidth;
          _tabWidth = tabWidth;
          if (_ticker == null || !_ticker!.isActive) {
            _cx = _centreOf(widget.currentIndex);
            _targetX = _cx;
            _trail = 0;
            _deform = 0;
            _vx = 0;
          }
        }
        final safeBottom = MediaQuery.of(context).padding.bottom;

        return SizedBox(
          height: _barHeight + safeBottom,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              // The bar colour fills the safe-area strip below the bar too,
              // so the system gesture pill sits on the bar and the two read as
              // one surface instead of a white bar over the app background.
              Positioned(
                top: _barHeight,
                left: 0,
                right: 0,
                bottom: 0,
                child: ColoredBox(color: barColor),
              ),
              // The bar itself: its top edge IS the wave (see
              // _WaveBarPainter — a port of the space's `draw()`).
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: _barHeight,
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _frame,
                    builder: (context, child) => CustomPaint(
                      painter: _WaveBarPainter(
                        waveCx: _cx - _trail,
                        amp: _amp * (1 - 0.18 * _deform),
                        half: _half + 10 * _deform,
                        lean: _trail * 0.7,
                        barColor: barColor,
                        lineColor: lineColor,
                      ),
                    ),
                  ),
                ),
              ),
              // The four tabs: icons centred in the bar body
              // (padding-top 60), labels below.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: _barHeight,
                child: AnimatedBuilder(
                  animation: _frame,
                  builder: (context, child) {
                    // Fractional tab index of the travelling circle
                    // (0.0 = Today … 3.0 = Ranking), mirrored in RTL.
                    final travel = _isRtl
                        ? (_barWidth - _cx) / _tabWidth - 0.5
                        : _cx / _tabWidth - 0.5;
                    return Row(
                      children: <Widget>[
                        for (int i = 0; i < _navIcons.length; i++)
                          Expanded(
                            child: _WaveNavTab(
                              icon: _navIcons[i],
                              label: widget.labels[i],
                              activeness: (1 - (travel - i).abs()).clamp(
                                0.0,
                                1.0,
                              ),
                              inactiveColor: inactiveColor,
                              activeColor: activeLabelColor,
                              pressed: _pressedIndex == i,
                              showDot:
                                  i == 0 &&
                                  widget.todayDotVisible &&
                                  widget.currentIndex != 0,
                              onTap: () => widget.onTap(i),
                              onTapDown: () =>
                                  setState(() => _pressedIndex = i),
                              onTapUp: () =>
                                  setState(() => _pressedIndex = null),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              // THE floating green circle — one overlay for all
              // four tabs, travelling with the spring. No pulse
              // ring (removed by the user in the wave space).
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _frame,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(
                        _cx - _circleSize / 2,
                        _circleCy - _circleSize / 2 - 4 * _deform,
                      ),
                      child: child,
                    ),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.diagonal3Values(
                          1 + 0.09 * _deform,
                          1 - 0.05 * _deform,
                          1,
                        ),
                        child: Container(
                          width: _circleSize,
                          height: _circleSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              // CSS `linear-gradient(150deg, …)`.
                              begin: const Alignment(-0.5, -0.87),
                              end: const Alignment(0.5, 0.87),
                              colors: isDark
                                  ? const <Color>[
                                      Color(0xFF146B5C),
                                      Color(0xFF0A453C),
                                    ]
                                  : const <Color>[
                                      Color(0xFF12685A),
                                      Color(0xFF0A453C),
                                    ],
                            ),
                            boxShadow: const <BoxShadow>[],
                          ),
                          child: Center(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              // In-place fade + scale only: the icon fades
                              // where it sits, never sliding or spinning.
                              transitionBuilder: (child, animation) {
                                final curved = CurvedAnimation(
                                  parent: animation,
                                  curve: Curves.easeOutCubic,
                                );
                                return FadeTransition(
                                  opacity: curved,
                                  child: ScaleTransition(
                                    scale: Tween<double>(
                                      begin: 0.86,
                                      end: 1,
                                    ).animate(curved),
                                    child: child,
                                  ),
                                );
                              },
                              child: HugeIcon(
                                key: ValueKey<int>(_circleIconIndex),
                                icon: _navIcons[_circleIconIndex],
                                size: 27,
                                strokeWidth: 1.8,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The bar's top edge — a port of the wave space's `draw()`:
/// the top line at y=42 rises into a dome peaking at `BASE-AMP`
/// with half-width `half` around `waveCx`, stretched on its
/// trailing side by `lean`; control points are pushed well out
/// from the circle so the dome keeps a clear, even gap around it.
/// Near the edges the wave itself forms the 28px corner.
class _WaveBarPainter extends CustomPainter {
  _WaveBarPainter({
    required this.waveCx,
    required this.amp,
    required this.half,
    required this.lean,
    required this.barColor,
    required this.lineColor,
  });

  final double waveCx;
  final double amp;
  final double half;
  final double lean;
  final Color barColor;
  final Color lineColor;

  static const double _base = 42;
  static const double _corner = 28;
  static const double _barHeight = 118;

  static double _n(double v) => (v * 10).round() / 10;

  Path _path(double width) {
    final wx = waveCx;
    final peak = _base - amp;
    final halfL = half + lean;
    final halfR = half - lean;
    final c1L = halfL - 20;
    final c2L = halfL - 23;
    final c1R = halfR - 20;
    final c2R = halfR - 23;
    final path = Path()..moveTo(0, _barHeight);
    if (wx - halfL >= _corner) {
      path
        ..lineTo(0, _base + _corner)
        ..quadraticBezierTo(0, _base, _corner, _base)
        ..lineTo(_n(wx - halfL), _base);
    } else {
      path
        ..lineTo(0, _base + _corner)
        ..quadraticBezierTo(0, _base, _n(wx - halfL), _base);
    }
    path
      ..cubicTo(_n(wx - c1L), _base, _n(wx - c2L), _n(peak), _n(wx), _n(peak))
      ..cubicTo(
        _n(wx + c2R),
        _n(peak),
        _n(wx + c1R),
        _base,
        _n(wx + halfR),
        _base,
      );
    if (wx + halfR <= width - _corner) {
      path
        ..lineTo(width - _corner, _base)
        ..quadraticBezierTo(width, _base, width, _base + _corner);
    } else {
      path.quadraticBezierTo(width, _base, width, _base + _corner);
    }
    path
      ..lineTo(width, _barHeight)
      ..close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _path(size.width);
    // The 1px top border, following the wave curve (the HTML
    // strokes the same path).
    canvas
      ..drawPath(path, Paint()..color = barColor)
      ..drawPath(
        path,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
  }

  @override
  bool shouldRepaint(_WaveBarPainter old) {
    return waveCx != old.waveCx ||
        amp != old.amp ||
        half != old.half ||
        lean != old.lean ||
        barColor != old.barColor ||
        lineColor != old.lineColor;
  }
}

/// The four nav icons — Hugeicons stroke-rounded, outline only,
/// the same glyph in both states:
///   Today   — `HugeIcons.strokeRoundedHome01` (plain house).
///   Mushaf  — `HugeIcons.strokeRoundedQuran01` (open Quran on a
///             rehal X-shaped stand).
///   Groups  — `HugeIcons.strokeRoundedUserGroup` (three people).
///   Ranking — `HugeIcons.strokeRoundedTrophy` (trophy).
const List<List<List<dynamic>>> _navIcons = <List<List<dynamic>>>[
  HugeIcons.strokeRoundedHome01,
  HugeIcons.strokeRoundedQuran01,
  HugeIcons.strokeRoundedUserGroup,
  HugeIcons.strokeRoundedTrophy,
];

/// One tab of the wave nav: its own 26px outline icon (muted)
/// and its label, centred in the bar body — padding-top 60px,
/// gap 5px, label 12.5px w600 (active w700, scaled 1.07).
/// As the circle arrives (`activeness` 0 → 1) the icon fades and
/// rises into it (opacity 0, translateY(-15px), scale .6), like
/// the wave space's `.navbtn.active .ic`.
class _WaveNavTab extends StatelessWidget {
  const _WaveNavTab({
    required this.icon,
    required this.label,
    required this.activeness,
    required this.inactiveColor,
    required this.activeColor,
    required this.pressed,
    required this.showDot,
    required this.onTap,
    required this.onTapDown,
    required this.onTapUp,
  });

  final List<List<dynamic>> icon;
  final String label;

  /// 0 = circle far away, 1 = circle arrived on this tab.
  final double activeness;
  final Color inactiveColor;
  final Color activeColor;
  final bool pressed;
  final bool showDot;
  final VoidCallback onTap;
  final VoidCallback onTapDown;
  final VoidCallback onTapUp;

  @override
  Widget build(BuildContext context) {
    final iconColor = Color.lerp(inactiveColor, activeColor, activeness)!;
    final labelColor = Color.lerp(inactiveColor, activeColor, activeness)!;
    // The icon under the arrived circle fades away. The fade rides the ink's
    // own alpha instead of an `Opacity`: an `Opacity` around it opens a
    // `saveLayer` on **every frame** of the spring, which is both a per-frame
    // cost and one more composited layer on the devices that showed black
    // squares while the indicator travelled.
    final fadedIconColor = iconColor.withValues(alpha: 1 - activeness);
    final iconScale = 1 - 0.4 * activeness;
    return GestureDetector(
      onTap: onTap,
      onTapDown: (_) => onTapDown(),
      onTapUp: (_) => onTapUp(),
      onTapCancel: onTapUp,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        height: 118,
        // StackFit.expand is the whole point: without it the
        // Column below sizes to its widest child (the label) and
        // the Stack's default topStart alignment pins that narrow
        // column to the tab's right edge in RTL — so every
        // icon+label sat right-shifted by (tabWidth-labelWidth)/2
        // instead of on the tab centre, and the narrow Today
        // group sat against the screen edge. With expand the
        // Column fills the full tab width and centres its
        // children on the tab centre, exactly like the wave
        // space's `align-items:center` on the full-width button.
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: <Widget>[
            Column(
              children: <Widget>[
                const SizedBox(height: 60),
                Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..translateByDouble(0, -15 * activeness, 0, 1)
                    ..scaleByDouble(iconScale, iconScale, iconScale, 1),
                  child: Transform.scale(
                    scale: pressed ? 0.88 : 1.0,
                    child: HugeIcon(
                      icon: icon,
                      size: 26,
                      strokeWidth: 1.8,
                      color: fadedIconColor,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Transform.scale(
                  scale:
                      (pressed ? (activeness > 0.5 ? 1.02 : 0.95) : 1.0) *
                      (1 + 0.07 * activeness),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: activeness > 0.5
                          ? FontWeight.w700
                          : FontWeight.w600,
                      height: 1.2,
                      color: labelColor,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ],
            ),
            if (showDot)
              // Red dot on the Today tab, above its icon.
              Positioned(
                top: 54,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    margin: const EdgeInsets.only(left: 36),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: KhatwaColors.danger,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Theme.of(context).cardColor,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Top bar, exactly as in the prototype's Today header (RTL):
/// 42px solid emerald avatar with the first letter of the name
/// (17px bold white) at the right, greeting column beside it
/// ("السلام عليكم" 13px muted above the name 20px bold), and a
/// plain 48px bell at the far left with a 21px red badge
/// (11.5px w800, 2px background-coloured border) at its top.
class KhatwaTopBar extends StatelessWidget {
  const KhatwaTopBar({
    required this.onAvatarTap,
    required this.onBellTap,
    required this.userName,
    super.key,
    this.avatarUrl,
    this.greeting,
    this.unreadCount = 0,
    this.onMegaphoneTap,
  });

  final String? avatarUrl;
  final String userName;
  final String? greeting;
  final int unreadCount;
  final VoidCallback onAvatarTap;
  final VoidCallback onBellTap;

  /// Opens «رأيك مسموع». When null the megaphone is not drawn at all — the
  /// builder still places it beside the bell, so a caller that has the screen
  /// always shows it.
  final VoidCallback? onMegaphoneTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return ConstrainedBox(
      // 48 is the design's bar height, and a **floor**: at a 1.3× system font
      // the greeting and the name need more than 48, and a bar that grows is
      // better than one that paints the overflow stripes.
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: <Widget>[
          // The avatar opens Settings, and nothing said so. The badge below
          // says it without taking the tap: the whole avatar is still the
          // button, exactly as before.
          Semantics(
            button: true,
            label: l10n.settingsTitle,
            child: InkWell(
              onTap: onAvatarTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 42,
                height: 42,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    // The member's own photo, through the app's disk cache,
                    // over the emerald disc and the initial: the disc is always
                    // painted first, so a photo that is still loading (or
                    // missing) never leaves a hole in the header — and never
                    // shows a black square.
                    KhatwaAvatar(
                      name: userName,
                      imageUrl: avatarUrl,
                      size: 42,
                      // HTML dark mode: the avatar is the lighter emerald
                      // with a dark-green letter (#07332B on #45B08F);
                      // light mode is solid emerald with a white letter.
                      backgroundColor: isDark
                          ? KhatwaColors.emeraldDark
                          : KhatwaColors.emerald,
                      foregroundColor: isDark
                          ? const Color(0xFF07332B)
                          : Colors.white,
                    ),
                    // A gear on the corner, placed like a verified mark:
                    // `bottom-end`, so the ambient direction mirrors it for
                    // RTL and it sits away from the name. Its ground is the
                    // page's own card colour and its glyph the app's primary
                    // emerald, so it reads over a photo and over the letter
                    // disc, in light and in dark — no new colour is invented.
                    PositionedDirectional(
                      end: -3,
                      bottom: -3,
                      child: Container(
                        width: 17,
                        height: 17,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isDark
                              ? KhatwaColors.darkCard
                              : KhatwaColors.lightCard,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark
                                ? KhatwaColors.darkLine
                                : KhatwaColors.lightLine,
                          ),
                        ),
                        child: Icon(
                          LucideIcons.settings,
                          size: 10,
                          color: isDark
                              ? KhatwaColors.emeraldDark
                              : KhatwaColors.emerald,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  greeting ?? l10n.greeting,
                  style: TextStyle(
                    fontSize: 13,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                Text(
                  userName,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
          // «رأيك مسموع» sits beside the bell, on its own visual line: same
          // 48dp touch area, same ink, lifted 2dp inside it, and a quick 0.92
          // shrink on press — no disc, no badge, no glow.
          if (onMegaphoneTap != null)
            KhatwaPressScale(
              pressedScale: 0.92,
              child: Semantics(
                button: true,
                label: l10n.suggestionsEntryLabel,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Transform.translate(
                    offset: const Offset(0, -2),
                    child: IconButton(
                      onPressed: onMegaphoneTap,
                      padding: EdgeInsets.zero,
                      icon: KhatwaMegaphone(color: ink, size: 26),
                    ),
                  ),
                ),
              ),
            ),
          SizedBox(
            width: 48,
            height: 48,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                IconButton(
                  onPressed: onBellTap,
                  padding: EdgeInsets.zero,
                  // HTML `#bellBtn .m`: 26px, plain (no background,
                  // no border) on the 48px button.
                  icon: Icon(LucideIcons.bell, size: 26, color: ink),
                ),
                if (unreadCount > 0)
                  Positioned(
                    top: 4,
                    right: 3,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(5, 1, 5, 0),
                      decoration: BoxDecoration(
                        color: KhatwaColors.danger,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isDark
                              ? KhatwaColors.darkBackground
                              : KhatwaColors.lightBackground,
                          width: 2,
                        ),
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 21,
                        minHeight: 21,
                      ),
                      child: Text(
                        '$unreadCount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          height: 1.35,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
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

/// The HTML sheet motion (`.sheet` in the prototype):
/// `translateY(105%) → 0` in `.34s cubic-bezier(.2,.85,.25,1)`.
/// Flutter's modal sheet slides from 100% of its own height, which
/// is the same visible effect — the sheet starts fully below the
/// screen either way — so the HTML curve + duration are applied
/// through [AnimationStyle] on the standard route. Using the
/// standard route (instead of a hand-rolled dialog) keeps the
/// HTML behaviour that is NOT in the curve: drag-down to dismiss
/// and tap-the-scrim to dismiss.
const Cubic kKhatwaSheetCurve = Cubic(0.2, 0.85, 0.25, 1);
const Duration kKhatwaSheetDuration = Duration(milliseconds: 340);

/// The grab handle every sheet carries (HTML `.grab`): 44×5, line
/// colour. Drawn by [showKhatwaSheet]; a sheet must not draw its
/// own second one.
class KhatwaSheetGrabHandle extends StatelessWidget {
  const KhatwaSheetGrabHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    return Center(
      child: Container(
        width: 44,
        height: 5,
        margin: const EdgeInsets.only(top: 2, bottom: 16),
        decoration: BoxDecoration(
          color: line,
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

/// The sheet route. The HTML backdrop (`.overlay`) is
/// `rgba(5,20,15,.55)` plus `backdrop-filter: blur(3px)`.
///
/// **The blur is deliberately not drawn.** A `BackdropFilter` wrapped around
/// the route's full-screen barrier blurs an *animating* scrim: on the opening
/// frames the barrier is still transparent, so the filter samples an empty
/// backdrop and paints a black rectangle (the "black box" flash), and it forces
/// a `saveLayer` on every frame of the transition besides. The barrier is the
/// plain dim the caller passes (`modalBarrierColor`); the toast keeps its own
/// small, clipped blur because that one is card-sized and static. This thin
/// wrapper keeps one route for every sheet, so drag-to-dismiss and
/// tap-the-scrim behaviour stay in one place.
class _KhatwaBottomSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _KhatwaBottomSheetRoute({
    required super.builder,
    required super.isScrollControlled,
    super.capturedThemes,
    super.barrierLabel,
    super.barrierOnTapHint,
    super.backgroundColor,
    super.elevation,
    super.shape,
    super.clipBehavior,
    super.constraints,
    super.modalBarrierColor,
    super.isDismissible,
    super.enableDrag,
    super.showDragHandle,
    super.scrollControlDisabledMaxHeightRatio,
    super.settings,
    super.requestFocus,
    super.transitionAnimationController,
    super.anchorPoint,
    super.useSafeArea,
    super.sheetAnimationStyle,
  });
}

/// Drag-to-dismiss from a sheet's HEAD, down only.
///
/// Wraps a sheet's content in a [Stack] with a transparent strip
/// over the top 36px — the grab-handle zone (every sheet in the
/// app draws its 44×5 handle first, ~12–17px from the sheet's top
/// edge). The strip owns an explicit vertical-drag detector that
/// pops the sheet when the finger pulls DOWN past 48px or flicks
/// down fast. Dragging UP never dismisses: upward movement is
/// clamped to 0 and an upward velocity is negative, so neither
/// condition can fire.
///
/// Why a strip instead of the framework's own sheet drag:
/// `BottomSheet` wraps its child in a drag detector, but the
/// sheet's inner scroll view claims vertical drags first whenever
/// the content can scroll — i.e. whenever it is taller than the
/// sheet — so on tall sheets (member sheet, group log,
/// notifications) no drag from anywhere dismissed the sheet at
/// all. This strip sits deeper than the scroll view (it overlays
/// the content), so its detector wins the gesture arena for drags
/// starting on the head. Drags starting on the body keep the
/// framework behaviour (they dismiss when the content cannot
/// scroll); taps pass straight through the strip — it registers
/// no tap recogniser — and horizontal drags are untouched.
class _KhatwaSheetHeadDrag extends StatefulWidget {
  const _KhatwaSheetHeadDrag({required this.child});

  final Widget child;

  @override
  State<_KhatwaSheetHeadDrag> createState() => _KhatwaSheetHeadDragState();
}

class _KhatwaSheetHeadDragState extends State<_KhatwaSheetHeadDrag> {
  /// Downward drag distance since touch-down, clamped at 0 so an
  /// upward drag can never count toward dismissal. Plain field,
  /// no setState: nothing visual changes while dragging; the
  /// sheet closes with its normal reverse animation on pop.
  double _downDy = 0;

  void _reset() {
    _downDy = 0;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 36,
          child: GestureDetector(
            key: const ValueKey<String>('sheet-head-drag'),
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (details) {
              _downDy = (_downDy + details.delta.dy).clamp(0, double.infinity);
            },
            onVerticalDragEnd: (details) {
              final dy = _downDy;
              final velocity = details.velocity.pixelsPerSecond.dy;
              _reset();
              // DOWN only: a 48px+ pull, or a fast downward flick.
              if (dy > 48 || velocity > 500) {
                Navigator.of(context).maybePop();
              }
            },
            onVerticalDragCancel: _reset,
            child: Container(color: Colors.transparent),
          ),
        ),
      ],
    );
  }
}

/// Drop-in replacement for [showModalBottomSheet] with the HTML
/// sheet backdrop as a plain dim: the caller's [barrierColor] (or
/// the theme default), with no `blur(3px)` — a full-screen blur
/// forces a `saveLayer` every frame and made sheets stutter. Same
/// parameters, same behaviour otherwise (drag-down to dismiss,
/// tap-the-scrim to dismiss).
///
/// Drag-down works from the sheet's HEAD on every sheet, not just
/// from the body: the content is wrapped in [_KhatwaSheetHeadDrag],
/// whose transparent strip over the top 36px (the grab handle
/// sits ~12–17px from the sheet's top edge on every sheet — the
/// route strips the top safe-area padding in both `useSafeArea`
/// modes) owns an explicit DOWN-only drag that pops the sheet.
/// That strip is needed because Flutter's own sheet drag is
/// swallowed by the sheet's scroll view whenever the content is
/// taller than the sheet (e.g. the member sheet, 11px over): the
/// scroll view claims the vertical drag and the sheet never sees
/// it, so no drag from anywhere on the sheet dismissed it. The
/// head strip sits deeper than the scroll view, so its detector
/// wins the gesture arena; dragging UP never dismisses.
Future<T?> showKhatwaModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  String? barrierLabel,
  double? elevation,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? constraints,
  Color? barrierColor,
  bool isScrollControlled = false,
  double scrollControlDisabledMaxHeightRatio = 9.0 / 16.0,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useSafeArea = false,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,
  Offset? anchorPoint,
  AnimationStyle? sheetAnimationStyle,
  bool? requestFocus,
}) {
  assert(
    debugCheckHasMediaQuery(context),
    'Khatwa sheet requires a MediaQuery ancestor.',
  );
  assert(
    debugCheckHasMaterialLocalizations(context),
    'Khatwa sheet requires MaterialLocalizations.',
  );

  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final localizations = MaterialLocalizations.of(context);
  return navigator.push(
    _KhatwaBottomSheetRoute<T>(
      // Every sheet gets the head-drag strip (see
      // [_KhatwaSheetHeadDrag]): drag down from the grab handle
      // dismisses, drag up never does.
      builder: (context) => _KhatwaSheetHeadDrag(child: builder(context)),
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      isScrollControlled: isScrollControlled,
      scrollControlDisabledMaxHeightRatio: scrollControlDisabledMaxHeightRatio,
      barrierLabel: barrierLabel ?? localizations.scrimLabel,
      barrierOnTapHint: localizations.scrimOnTapHint(
        localizations.bottomSheetLabel,
      ),
      backgroundColor: backgroundColor,
      elevation: elevation,
      shape: shape,
      clipBehavior: clipBehavior,
      constraints: constraints,
      isDismissible: isDismissible,
      modalBarrierColor:
          barrierColor ?? Theme.of(context).bottomSheetTheme.modalBarrierColor,
      enableDrag: enableDrag,
      showDragHandle: showDragHandle,
      settings: routeSettings,
      transitionAnimationController: transitionAnimationController,
      anchorPoint: anchorPoint,
      useSafeArea: useSafeArea,
      sheetAnimationStyle: sheetAnimationStyle,
      requestFocus: requestFocus,
    ),
  );
}

/// Opens a bottom sheet exactly like the HTML `openSheet()`.
///
/// SIZING — the sheet sizes itself to its CONTENT, from the
/// bottom up, fully filled with NO empty space below: short
/// content gets a short sheet; as content grows the sheet grows
/// with it, but only up to the HTML limit (86% of the screen
/// height), where it stops growing and scrolls INSIDE instead.
/// That is why the [builder] must return a plain, non-scrolling
/// widget — normally a `Column(mainAxisSize: MainAxisSize.min)`
/// — and NOT a `ListView` (a ListView expands to the full 86%
/// and leaves the empty space below short content that this
/// helper exists to remove). A list inside a sheet is a finite
/// `Column` of rows, or a `ListView` with `shrinkWrap: true` and
/// `physics: NeverScrollableScrollPhysics`.
///
/// The helper also owns what every sheet shares, so callers do
/// not repeat it: the grab handle, the 12/20/22 sheet padding,
/// the keyboard lift (`viewInsets.bottom` — sheets with a text
/// field must NOT add it again themselves), the 26px top radius,
/// the card background, the `rgba(5,20,15,.55)` scrim (no blur)
/// (see [showKhatwaModalBottomSheet]), and the HTML .34s entrance.
Future<T?> showKhatwaSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool isDismissible = true,
  Future<void> Function()? onRefresh,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showKhatwaModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: isDismissible,
    // HTML `.overlay`: rgba(5,20,15,.55).
    barrierColor: const Color.fromRGBO(5, 20, 15, 0.55),
    backgroundColor: isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    // HTML `.sheet`: max-height 86%.
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.86,
    ),
    sheetAnimationStyle: const AnimationStyle(
      duration: kKhatwaSheetDuration,
      reverseDuration: kKhatwaSheetDuration,
      curve: kKhatwaSheetCurve,
      reverseCurve: kKhatwaSheetCurve,
    ),
    builder: (sheetContext) =>
        _KhatwaSheetBody(onRefresh: onRefresh, child: builder(sheetContext)),
  );
}

/// The shell [showKhatwaSheet] wraps every sheet's content in:
/// a scroll view capped by the route's 86% max-height (so the
/// sheet grows with its content, then scrolls inside), the HTML
/// sheet padding, the grab handle, and the keyboard lift.
class _KhatwaSheetBody extends StatelessWidget {
  const _KhatwaSheetBody({required this.child, this.onRefresh});

  final Widget child;

  /// When the sheet's content is a live list, pulling it re-reads that list.
  /// A sheet without it behaves exactly as before (a plain scroll view).
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    // 0 while the keyboard is closed; the keyboard height while
    // it is open (join-by-code / go-to / report sheets).
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    final scroll = SingleChildScrollView(
      // A short sheet must still pull past its content, or the gesture would
      // be refused exactly when the inbox is empty.
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      child: Padding(
        // HTML `.sheet` padding: 12px 20px 22px.
        padding: EdgeInsets.fromLTRB(20, 12, 20, 22 + keyboard),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[const KhatwaSheetGrabHandle(), child],
        ),
      ),
    );
    final refresh = onRefresh;
    if (refresh == null) return scroll;
    return RefreshIndicator(
      color: KhatwaColors.emerald,
      onRefresh: refresh,
      child: scroll,
    );
  }
}

/// Toast: drops from the TOP of the screen — a glass card with a
/// coloured icon tile, title + detail, an optional action button,
/// a close button and a progress bar. Never shown where a
/// confirmation animation exists.
///
/// HTML `toast()`: top 56px + safe area, `toastIn` .46s
/// cubic-bezier(.34,1.38,.64,1) from translateY(-22px) scale(.96);
/// auto-hide after 3800ms (4800 for errors, 6500 with an action);
/// swipe right, left or up only — never down: the card follows
/// the finger (down clamped to 0), past 48px — or flicked — it
/// flies out the way it was swiped, otherwise it springs back
/// and the timer restarts at 2600ms.
///
/// HTML `toast()` also takes an `opts.icon` override: many calls
/// show a different icon than the type default (copy, key, users,
/// ...), so `show()` takes an optional `icon` too.
///
/// The progress bar is a CSS transition in HTML: dragging never
/// pauses it and a spring-back never refills it — only the hide
/// timer restarts at 2600ms.
///
/// SINGLE toast only: showing a new toast dismisses the one
/// already on screen first — toasts never stack.
enum ToastType { success, info, warning, error, gold }

/// Back-button state shared by the transient overlays ([KhatwaToast]
/// and [KhatwaSuccessFx]) and the screens that host them.
///
/// Toasts and the success FX are raw [OverlayEntry] insertions, NOT
/// routes — so the system back button would never reach them: back
/// would pop the screen underneath while the toast/FX stayed floating
/// over the previous screen (or exited the app while the FX was up).
/// The overlays therefore report themselves here, and every screen
/// wraps itself in [KhatwaBackScope], whose [PopScope] vetoes the
/// pop while a blocking overlay is up and dismisses the overlay
/// instead. Sheets and dialogs do not need this: they are routes,
/// so back closes them first natively.
class KhatwaOverlays {
  KhatwaOverlays._();

  /// True while a toast or success FX that wants the back button is
  /// on screen. The exit-confirm toast passes `blocksBack: false`
  /// to [KhatwaToast.show] so it never blocks the second press.
  static final ValueNotifier<bool> blockingVisible = ValueNotifier<bool>(false);

  static bool _toastBlocking = false;
  static bool _fxActive = false;

  static void _sync() {
    blockingVisible.value = _toastBlocking || _fxActive;
  }

  static void _setToastBlocking(bool value) {
    _toastBlocking = value;
    _sync();
  }

  static void _setFxActive(bool value) {
    _fxActive = value;
    _sync();
  }

  /// Dismiss whatever blocking overlay is on screen, if any.
  /// No-op when nothing is showing.
  static void dismissActive() {
    KhatwaToast.dismiss();
    KhatwaSuccessFx.dismiss();
  }
}

/// Wrap a pushed sub-screen in this so the system back button
/// dismisses a transient overlay (toast / success FX) first and
/// only pops the screen on the next press.
///
/// The scope's [PopScope] vetoes the pop while
/// [KhatwaOverlays.blockingVisible] is true; the vetoed press
/// dismisses the overlay instead. A pop that does go through (the
/// screen's own back button, `Navigator.pop`) dismisses any overlay
/// on the way out too, so no overlay ever lingers over the screen
/// below.
///
/// Sheets and dialogs are real routes and need no scope: back
/// closes them before it ever reaches the screen underneath.
class KhatwaBackScope extends StatelessWidget {
  const KhatwaBackScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: KhatwaOverlays.blockingVisible,
      builder: (context, blocking, child) {
        return PopScope(
          canPop: !blocking,
          onPopInvokedWithResult: (didPop, result) {
            // A vetoed press (didPop false) dismisses the overlay;
            // a pop that went through (didPop true) dismisses it
            // too, so it never lingers over the screen below.
            KhatwaOverlays.dismissActive();
          },
          child: child!,
        );
      },
      child: child,
    );
  }
}

class KhatwaToast {
  KhatwaToast._();

  /// The toast currently on screen, if any. A new toast removes
  /// it before inserting itself, so two toasts never overlap.
  static OverlayEntry? _activeEntry;

  static void show(
    BuildContext context, {
    required String title,
    String? detail,
    ToastType type = ToastType.info,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    // False for the exit-confirm toast: it must not block the
    // second back press that exits the app (see AppShell).
    bool blocksBack = true,
  }) {
    final overlay = Overlay.of(context);
    // Single toast: dismiss whatever is showing first.
    final previous = _activeEntry;
    if (previous != null && previous.mounted) previous.remove();
    _activeEntry = null;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _TopToast(
        title: title,
        detail: detail,
        type: type,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        onDismiss: () {
          if (_activeEntry == entry) _activeEntry = null;
          KhatwaOverlays._setToastBlocking(false);
          if (entry.mounted) entry.remove();
        },
      ),
    );
    _activeEntry = entry;
    KhatwaOverlays._setToastBlocking(blocksBack);
    overlay.insert(entry);
  }

  /// Dismiss the toast on screen, if any. No-op when none is
  /// showing. Used by [KhatwaOverlays.dismissActive] so the back
  /// button closes the toast before popping the screen.
  static void dismiss() {
    final entry = _activeEntry;
    _activeEntry = null;
    KhatwaOverlays._setToastBlocking(false);
    if (entry != null && entry.mounted) entry.remove();
  }
}

class _TopToast extends StatefulWidget {
  const _TopToast({
    required this.title,
    required this.detail,
    required this.type,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
    required this.onDismiss,
  });

  final String title;
  final String? detail;
  final ToastType type;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onDismiss;

  @override
  State<_TopToast> createState() => _TopToastState();
}

class _TopToastState extends State<_TopToast>
        // Two controllers live here (`_progress` + `_settle`), so this
        // must be the multi-ticker mixin: SingleTicker... throws the
        // moment the second controller is created (e.g. a second toast,
        // or dispose after the first ticker exists).
        with
        TickerProviderStateMixin {
  /// HTML durations: 3800ms, 4800 for errors, 6500 with an action.
  int get _durationMs => widget.actionLabel != null
      ? 6500
      : widget.type == ToastType.error
      ? 4800
      : 3800;

  /// The progress bar shrinks 100% → 0 over the toast's life.
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _durationMs),
  )..forward();

  Timer? _hideTimer;
  Offset _drag = Offset.zero;
  double _dragOpacity = 1;
  double _dragScale = 1;
  bool _dragging = false;
  bool _leaving = false;
  bool _actionUndoing = false;
  Offset _velocity = Offset.zero;
  DateTime _lastMove = DateTime.now();
  Offset _lastPos = Offset.zero;

  /// HTML: a drag never starts on a button — the action / close
  /// buttons keep their taps; only the rest of the card drags.
  final GlobalKey _actionKey = GlobalKey();
  final GlobalKey _closeKey = GlobalKey();

  bool _hitButton(Offset globalPosition) {
    for (final key in <GlobalKey>[_actionKey, _closeKey]) {
      final buttonContext = key.currentContext;
      if (buttonContext == null) continue;
      final box = buttonContext.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      if ((box.localToGlobal(Offset.zero) & box.size).contains(
        globalPosition,
      )) {
        return true;
      }
    }
    return false;
  }

  /// Settles the card after a drag: springs it back, or flies it
  /// out the way it was swiped.
  late final AnimationController _settle = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    _armHideTimer(Duration(milliseconds: _durationMs));
  }

  void _armHideTimer(Duration after) {
    _hideTimer?.cancel();
    _hideTimer = Timer(after, _hide);
  }

  void _hide() {
    if (_leaving) return;
    _leaving = true;
    _hideTimer?.cancel();
    // HTML `.leaving`: fades and rises 16px over .24s.
    _settle
      ..duration = const Duration(milliseconds: 240)
      ..reset();
    final fade = Tween<double>(
      begin: 1,
      end: 0,
    ).animate(CurvedAnimation(parent: _settle, curve: Curves.ease));
    final rise = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(0, -16),
    ).animate(CurvedAnimation(parent: _settle, curve: Curves.ease));
    void onTick() {
      if (mounted) {
        setState(() {
          _dragOpacity = fade.value;
          _drag = rise.value;
        });
      }
    }

    _settle.addListener(onTick);
    unawaited(
      _settle.forward().then((_) {
        _settle.removeListener(onTick);
        widget.onDismiss();
      }),
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _progress.dispose();
    _settle.dispose();
    super.dispose();
  }

  /// HTML per-type accent pair (tile gradient) and icon.
  /// `widget.icon` is the HTML `opts.icon` override, when a call
  /// shows a different icon than its type default.
  ({Color accent, Color accent2, IconData icon}) get _style {
    switch (widget.type) {
      case ToastType.success:
        return (
          accent: const Color(0xFF1E8E5A),
          accent2: const Color(0xFF0E5A4F),
          icon: widget.icon ?? LucideIcons.check,
        );
      case ToastType.error:
        return (
          accent: const Color(0xFFC4443B),
          accent2: const Color(0xFF93302A),
          icon: widget.icon ?? LucideIcons.x,
        );
      case ToastType.warning:
        return (
          accent: const Color(0xFFD9822B),
          accent2: const Color(0xFFA85E16),
          icon: widget.icon ?? LucideIcons.clock,
        );
      case ToastType.info:
        return (
          accent: const Color(0xFF2F6FA3),
          accent2: const Color(0xFF1D4D78),
          icon: widget.icon ?? LucideIcons.bell,
        );
      case ToastType.gold:
        return (
          accent: const Color(0xFFC08A2E),
          accent2: const Color(0xFF8A5E14),
          icon: widget.icon ?? LucideIcons.star,
        );
    }
  }

  void _onPanStart(DragStartDetails details) {
    if (_leaving || _hitButton(details.globalPosition)) return;
    _dragging = true;
    _hideTimer?.cancel();
    // HTML: the progress bar is a CSS transition — dragging never
    // pauses it, so neither do we; it keeps shrinking while held.
    _lastMove = DateTime.now();
    _lastPos = details.globalPosition;
    _velocity = Offset.zero;
    setState(() {});
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (!_dragging || _leaving) return;
    final now = DateTime.now();
    final dt = now.difference(_lastMove);
    if (dt.inMilliseconds > 0) {
      final step = details.globalPosition - _lastPos;
      final instant = step / (dt.inMilliseconds / 1000);
      // HTML velocity: 0.6 old + 0.4 new, down clamped to 0.
      _velocity = Offset(
        _velocity.dx * 0.6 + instant.dx * 0.4,
        math.min(0, _velocity.dy * 0.6 + instant.dy * 0.4),
      );
    }
    _lastMove = now;
    _lastPos = details.globalPosition;
    setState(() {
      _drag += details.delta;
      // Down never moves it.
      if (_drag.dy > 0) _drag = Offset(_drag.dx, 0);
      final dist = _drag.distance;
      _dragScale = 1 - math.min(0.05, dist / 1600);
      _dragOpacity = math.max(0.2, 1 - dist / 320);
    });
  }

  void _onPanEnd(DragEndDetails details) {
    if (!_dragging || _leaving) return;
    _dragging = false;
    final dist = _drag.distance;
    final speed = _velocity.distance / 1000;
    if (dist > 48 || (speed > 0.45 && dist > 12)) {
      // Flung: keep going the way the finger threw it.
      final len = dist == 0 ? 1 : dist;
      final throwDist = _drag.dx.abs() >= _drag.dy.abs() ? 480 : 210;
      final target = Offset(
        _drag.dx / len * throwDist,
        _drag.dy / len * throwDist,
      );
      _settle
        ..duration = const Duration(milliseconds: 320)
        ..reset();
      final fling = Tween<Offset>(begin: _drag, end: target).animate(
        CurvedAnimation(parent: _settle, curve: const Cubic(0.3, 0.7, 0.3, 1)),
      );
      final fade = Tween<double>(
        begin: _dragOpacity,
        end: 0,
      ).animate(CurvedAnimation(parent: _settle, curve: Curves.ease));
      void onTick() {
        if (mounted) {
          setState(() {
            _drag = fling.value;
            _dragOpacity = fade.value;
            _dragScale = 0.95;
          });
        }
      }

      _settle.addListener(onTick);
      unawaited(
        _settle.forward().then((_) {
          _settle.removeListener(onTick);
          widget.onDismiss();
        }),
      );
    } else {
      // Springs back into place; the timer restarts at 2600ms.
      _settle
        ..duration = const Duration(milliseconds: 420)
        ..reset();
      final back = Tween<Offset>(begin: _drag, end: Offset.zero).animate(
        CurvedAnimation(
          parent: _settle,
          curve: const Cubic(0.34, 1.45, 0.64, 1),
        ),
      );
      final fade = Tween<double>(
        begin: _dragOpacity,
        end: 1,
      ).animate(CurvedAnimation(parent: _settle, curve: Curves.ease));
      void onTick() {
        if (mounted) {
          setState(() {
            _drag = back.value;
            _dragOpacity = fade.value;
            _dragScale = 1;
          });
        }
      }

      _settle.addListener(onTick);
      unawaited(
        _settle.forward().then((_) {
          _settle.removeListener(onTick);
          if (mounted) {
            // HTML: after a spring-back only the hide timer restarts
            // at 2600ms — the progress bar was never paused and never
            // refills; it stays wherever it had shrunk to.
            _armHideTimer(const Duration(milliseconds: 2600));
          }
        }),
      );
    }
  }

  void _onActionTap() {
    if (widget.onAction == null) {
      _hide();
      return;
    }
    setState(() => _actionUndoing = true);
    // HTML: the undo icon spins .45s (undoSpin), then the toast
    // hides and the callback runs.
    Future<void>.delayed(const Duration(milliseconds: 340), () {
      if (!mounted) return;
      final cb = widget.onAction;
      _hide();
      cb?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    // HTML `prefers-reduced-motion: reduce` disables the toast
    // animations; Flutter's equivalent is disableAnimations. «تقليل
    // التأثيرات» does the same for the shadow and the spring.
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final effectsOn = _effectsEnabled(context);
    final reduced = reduceMotion || !effectsOn;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final cardColor = isDark ? KhatwaColors.darkCard : Colors.white;
    final style = _style;
    return Positioned(
      // HTML: top calc(56px + safe-area-inset-top).
      top: MediaQuery.of(context).padding.top + 56,
      left: 16,
      right: 16,
      // Entrance: toastIn .46s cubic-bezier(.34,1.38,.64,1),
      // from translateY(-22px) scale(.96).
      // HTML: role="status" aria-live="polite".
      child: Semantics(
        liveRegion: true,
        label: widget.detail != null && widget.detail!.isNotEmpty
            ? '${widget.title}. ${widget.detail}'
            : widget.title,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: reduced ? Duration.zero : const Duration(milliseconds: 460),
          curve: reduced ? Curves.easeOut : const Cubic(0.34, 1.38, 0.64, 1),
          builder: (context, t, child) {
            // The entrance curve (Cubic .34,1.38,.64,1) overshoots
            // above 1 for the bounce — fine for translate/scale,
            // but Opacity asserts on values outside [0,1].
            return Opacity(
              opacity: (t * _dragOpacity).clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(_drag.dx, -22 * (1 - t) + _drag.dy),
                child: Transform.scale(
                  scale: (0.96 + 0.04 * t) * _dragScale,
                  child: child,
                ),
              ),
            );
          },
          child: GestureDetector(
            onPanStart: _onPanStart,
            onPanUpdate: _onPanUpdate,
            onPanEnd: _onPanEnd,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: RepaintBoundary(
                child: Container(
                  decoration: BoxDecoration(
                    // Opaque: a `gradient` overrides a `color` in a
                    // `BoxDecoration`, so the old translucent white gradient
                    // was the whole background and the toast showed the page
                    // through it. This is a solid card with a faint sheen.
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        cardColor,
                        if (isDark)
                          const Color(0xFF101C19)
                        else
                          const Color(0xFFF6FAF8),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: Colors.white.withValues(
                        alpha: isDark ? 0.16 : 0.7,
                      ),
                    ),
                    // «تقليل التأثيرات» drops the blurred shadow as well as
                    // the spring: a 48px shadow re-rasterised on every frame of
                    // the entrance is the expensive half of the card.
                    boxShadow: effectsOn
                        ? <BoxShadow>[
                            BoxShadow(
                              color: isDark
                                  ? Colors.black.withValues(alpha: 0.55)
                                  : const Color(0x3D0A281E),
                              blurRadius: 48,
                              offset: const Offset(0, 24),
                            ),
                            // HTML light: a second, smaller shadow under the
                            // big one (`0 4px 14px rgba(10,40,30,.10)`). The
                            // HTML inset top highlight has no Flutter
                            // BoxShadow equivalent.
                            if (!isDark)
                              const BoxShadow(
                                color: Color(0x1A0A281E),
                                blurRadius: 14,
                                offset: Offset(0, 4),
                              ),
                          ]
                        : const <BoxShadow>[],
                  ),
                  child: Stack(
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 13, 14, 15),
                        child: Row(
                          children: <Widget>[
                            // Coloured icon tile (42px, radius 14).
                            TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0, end: 1),
                              duration: reduceMotion
                                  ? Duration.zero
                                  : const Duration(milliseconds: 500),
                              curve: const Cubic(0.34, 1.56, 0.64, 1),
                              builder: (context, t, child) {
                                // HTML toastIcPop (.5s, .05s delay):
                                // scale .5 rotate -12° → 1.14 rotate
                                // 3° → 1.
                                final delayed = ((t * 500 - 50) / 500).clamp(
                                  0.0,
                                  1.0,
                                );
                                final scale = delayed < 0.6
                                    ? 0.5 +
                                          0.64 *
                                              Curves.easeOut.transform(
                                                delayed / 0.6,
                                              )
                                    : 1.14 -
                                          0.14 *
                                              Curves.easeInOut.transform(
                                                (delayed - 0.6) / 0.4,
                                              );
                                final rotation =
                                    (delayed < 0.6
                                        ? -12 +
                                              15 *
                                                  Curves.easeOut.transform(
                                                    delayed / 0.6,
                                                  )
                                        : 3 -
                                              3 *
                                                  Curves.easeInOut.transform(
                                                    (delayed - 0.6) / 0.4,
                                                  )) *
                                    3.14159 /
                                    180;
                                return Opacity(
                                  opacity: delayed,
                                  child: Transform.rotate(
                                    angle: rotation,
                                    child: Transform.scale(
                                      scale: scale,
                                      child: child,
                                    ),
                                  ),
                                );
                              },
                              child: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: <Color>[
                                      style.accent,
                                      style.accent2,
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                  boxShadow: <BoxShadow>[
                                    BoxShadow(
                                      color: style.accent.withValues(
                                        alpha: 0.45,
                                      ),
                                      blurRadius: 18,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  style.icon,
                                  size: 21,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    widget.title,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      height: 1.45,
                                      color: ink,
                                      fontFamily: AppTheme.fontFamily,
                                      // Raw OverlayEntry: no Material
                                      // ancestor, so the fallback text
                                      // style's yellow underline would
                                      // leak through without this —
                                      // same fix as the fx overlay.
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                  // HTML hides the detail line when
                                  // the message is empty.
                                  if (widget.detail != null &&
                                      widget.detail!.isNotEmpty)
                                    Text(
                                      widget.detail!,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        height: 1.65,
                                        color: muted,
                                        fontFamily: AppTheme.fontFamily,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (widget.actionLabel != null) ...<Widget>[
                              const SizedBox(width: 8),
                              TextButton.icon(
                                key: _actionKey,
                                onPressed: _actionUndoing ? null : _onActionTap,
                                icon: TweenAnimationBuilder<double>(
                                  tween: Tween<double>(
                                    begin: 0,
                                    end: _actionUndoing ? -1 : 0,
                                  ),
                                  duration: const Duration(milliseconds: 450),
                                  curve: const Cubic(0.34, 1.4, 0.64, 1),
                                  builder: (context, turns, child) =>
                                      Transform.rotate(
                                        angle: turns * 6.28318,
                                        child: child,
                                      ),
                                  child: const Icon(
                                    LucideIcons.undo2,
                                    size: 15,
                                  ),
                                ),
                                label: Text(widget.actionLabel!),
                                style: TextButton.styleFrom(
                                  backgroundColor: isDark
                                      ? KhatwaColors.darkSoft
                                      : KhatwaColors.lightSoft,
                                  foregroundColor: isDark
                                      ? KhatwaColors.emeraldDark
                                      : KhatwaColors.emerald,
                                  minimumSize: const Size(0, 40),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 15,
                                    vertical: 9,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    fontFamily: AppTheme.fontFamily,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 8),
                            SizedBox(
                              key: _closeKey,
                              width: 34,
                              height: 34,
                              child: Material(
                                color:
                                    (isDark
                                            ? KhatwaColors.darkSoft
                                            : KhatwaColors.lightSoft)
                                        .withValues(alpha: 0.7),
                                shape: const CircleBorder(),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: _hide,
                                  customBorder: const CircleBorder(),
                                  child: Icon(
                                    LucideIcons.x,
                                    size: 16,
                                    color: muted,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Progress bar: 3.5px, shrinking 100% → 0.
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          height: 3.5,
                          color: style.accent.withValues(alpha: 0.16),
                          child: AnimatedBuilder(
                            animation: _progress,
                            builder: (context, child) {
                              return Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: FractionallySizedBox(
                                  widthFactor: (1 - _progress.value).clamp(
                                    0.0,
                                    1.0,
                                  ),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: <Color>[
                                          style.accent2,
                                          style.accent,
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The colour tone of a success overlay. HTML `showFx` tones:
/// `success` (emerald ring + icon), `gold` (bid), `ice` (freeze),
/// `danger`. The ring and the icon both take the tone colour.
enum FxTone { success, gold, ice, danger }

extension on FxTone {
  /// Tone colour, brightness-aware: the success ring/icon is
  /// `--ok` (#1E8E5A) in light mode, but on the dark card (#142520)
  /// that dark green is nearly invisible — HTML dark `--pri`
  /// (#4CC5A5) is the readable equivalent there. Gold/ice/danger
  /// are bright enough in both themes and stay as the HTML has them.
  Color colorFor(bool isDark) {
    switch (this) {
      case FxTone.success:
        return isDark ? KhatwaColors.emeraldDark : KhatwaColors.success;
      case FxTone.gold:
        return KhatwaColors.gold;
      case FxTone.ice:
        return const Color(0xFF0284C7);
      case FxTone.danger:
        return KhatwaColors.danger;
    }
  }
}

/// Success overlay — the HTML `.fx` success popup, as native
/// Flutter motion, shared by every screen that shows one
/// (Today finish, Groups join, ...):
///
/// * dimmed backdrop fading in (.25s);
/// * a centred card (300px, radius 28) springing in from scale
///   .85 / 18px down (.4s spring);
/// * a 96px ring whose green arc draws itself (.65s) around a
///   44px icon that pops in at .25s;
/// * 28 gold/emerald/white confetti pieces falling for 1.5s;
/// * title 19px + detail 13.5px muted.
///
/// Auto-hides after 1.75s, exactly like the HTML `showFx`.
class KhatwaSuccessFx {
  KhatwaSuccessFx._();

  /// Dismisses the FX currently on screen, if any. Set by [show]
  /// so [KhatwaOverlays.dismissActive] can close the FX from the
  /// back button; cleared when the FX goes away.
  static VoidCallback? _dismissCurrent;

  static void show(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String detail,
    FxTone tone = FxTone.success,
    Duration duration = const Duration(milliseconds: 1750),
  }) {
    final overlay = Overlay.of(context);
    // Single FX: dismiss whatever is showing first, like the toast.
    KhatwaSuccessFx.dismiss();
    // Tap anywhere dismisses at once (the HTML overlay closes on
    // tap too); otherwise it auto-hides after [duration]. The
    // flag keeps the delayed auto-hide from removing an entry
    // that a tap already removed, and the timer is cancelled on
    // dismiss so no pending timer outlives the overlay.
    var dismissed = false;
    late OverlayEntry entry;
    Timer? timer;
    void dismiss() {
      if (dismissed) return;
      dismissed = true;
      timer?.cancel();
      if (_dismissCurrent == dismiss) _dismissCurrent = null;
      KhatwaOverlays._setFxActive(false);
      if (entry.mounted) entry.remove();
    }

    _dismissCurrent = dismiss;
    entry = OverlayEntry(
      builder: (context) => _SuccessFx(
        icon: icon,
        title: title,
        detail: detail,
        tone: tone,
        onTap: dismiss,
        onDone: () {
          if (entry.mounted) entry.remove();
        },
      ),
    );
    overlay.insert(entry);
    KhatwaOverlays._setFxActive(true);
    timer = Timer(duration, () {
      if (!dismissed) dismiss();
    });
  }

  /// Dismiss the FX on screen, if any. No-op when none is
  /// showing. Used by [KhatwaOverlays.dismissActive] so the back
  /// button closes the FX before popping the screen.
  static void dismiss() {
    _dismissCurrent?.call();
  }
}

class _SuccessFx extends StatefulWidget {
  const _SuccessFx({
    required this.icon,
    required this.title,
    required this.detail,
    required this.tone,
    required this.onTap,
    required this.onDone,
  });

  final IconData icon;
  final String title;
  final String detail;
  final FxTone tone;

  /// Tap anywhere on the overlay dismisses the FX at once.
  final VoidCallback onTap;
  final VoidCallback onDone;

  @override
  State<_SuccessFx> createState() => _SuccessFxState();
}

class _SuccessFxState extends State<_SuccessFx>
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

  /// One confetti piece: horizontal position, fall delay, colour.
  /// Seeded so the burst is identical every run (and in tests).
  /// Delays are in controller units (0..1 over 1900ms):
  /// at most 0.35s, like the HTML. Left and delay use unrelated
  /// golden-ratio multipliers so the pieces scatter randomly
  /// (like the HTML's independent Math.random calls) instead of
  /// lining up in a diagonal stream.
  late final List<({double left, double delay, Color color})> _pieces =
      List<({double left, double delay, Color color})>.generate(28, (i) {
        return (
          left: (i * 0.6180339887) % 1.0,
          delay: ((i * 0.3183098861) % 1.0) * 0.35 / 1.9,
          color: _confettiColors[i % _confettiColors.length],
        );
      });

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
    return Positioned.fill(
      // Tap anywhere dismisses — the overlay used to swallow
      // every tap (AbsorbPointer) and could only be waited out.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 250),
          builder: (context, fade, child) {
            return Opacity(opacity: fade, child: child);
          },
          child: Stack(
            children: <Widget>[
              // HTML .fx backdrop: rgba(5,20,15,.45) + blur(3px).
              // Dark mode: the screen behind is already near-black,
              // so the same dim + blur turns into a muddy smear —
              // soften both (dim .35, blur 2) so the background
              // stays recognisable and the card stays the focus.
              Positioned.fill(
                child: ColoredBox(
                  color: isDark
                      ? const Color(0x8005140F)
                      : const Color(0xA605140F),
                ),
              ),
              Align(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 400),
                  curve: const Cubic(0.34, 1.4, 0.64, 1),
                  builder: (context, t, child) {
                    return Transform.translate(
                      offset: Offset(0, 18 * (1 - t)),
                      child: Transform.scale(
                        scale: 0.85 + 0.15 * t,
                        child: child,
                      ),
                    );
                  },
                  child: Container(
                    width: 300,
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(28),
                      // Dark mode: the #142520 card against the
                      // blurred near-black backdrop is otherwise
                      // almost edgeless — a 1px dark --line border
                      // (the HTML dark --line token) separates it.
                      // Light keeps the HTML's borderless card.
                      border: isDark
                          ? Border.all(color: KhatwaColors.darkLine)
                          : null,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        // Confetti spans the whole card, padding
                        // included — like HTML .confetti inset:0
                        // inside .fx-card (overflow:hidden).
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(28),
                            child: AnimatedBuilder(
                              animation: _controller,
                              builder: (context, child) {
                                return Stack(
                                  children: <Widget>[
                                    for (final piece in _pieces)
                                      _FxConfettiPiece(
                                        progress:
                                            ((_controller.value - piece.delay) /
                                                    0.79)
                                                .clamp(0.0, 1.0),
                                        left: piece.left,
                                        // Dark mode: the HTML palette's
                                        // #0E5A4F piece is invisible
                                        // against the dark backdrop —
                                        // swap it for dark --pri
                                        // (#4CC5A5), the readable
                                        // equivalent. Light unchanged.
                                        color:
                                            isDark &&
                                                piece.color ==
                                                    const Color(0xFF0E5A4F)
                                            ? KhatwaColors.emeraldDark
                                            : piece.color,
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(26, 30, 26, 24),
                          child: Column(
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
                                      duration: const Duration(
                                        milliseconds: 650,
                                      ),
                                      curve: const Cubic(0.16, 1, 0.3, 1),
                                      builder: (context, progress, child) {
                                        return CustomPaint(
                                          size: const Size(96, 96),
                                          painter: _FxRingPainter(
                                            progress: progress,
                                            trackColor: track,
                                            progressColor: widget.tone.colorFor(
                                              isDark,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    TweenAnimationBuilder<double>(
                                      tween: Tween<double>(begin: 0, end: 1),
                                      duration: const Duration(
                                        milliseconds: 800,
                                      ),
                                      builder: (context, t, child) {
                                        // HTML fxIconPop (.55s, .25s delay,
                                        // cubic-bezier(.34,1.56,.64,1)):
                                        // 0%: scale .3, rotate -14°, opacity 0;
                                        // 60%: scale 1.18, rotate 4°,
                                        // opacity 1;
                                        // 100%: scale 1, rotate 0°.
                                        final delayed = ((t * 800 - 250) / 550)
                                            .clamp(0.0, 1.0);
                                        final eased = const Cubic(
                                          0.34,
                                          1.56,
                                          0.64,
                                          1,
                                        ).transform(delayed);
                                        final double scale;
                                        final double rotation;
                                        final double opacity;
                                        if (eased <= 0.6) {
                                          final q = eased / 0.6;
                                          scale = 0.3 + 0.88 * q;
                                          rotation =
                                              (-14 + 18 * q) * 3.14159 / 180;
                                          opacity = q;
                                        } else {
                                          final q = (eased - 0.6) / 0.4;
                                          scale = 1.18 - 0.18 * q;
                                          rotation =
                                              (4 - 4 * q) * 3.14159 / 180;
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
                                      child: Icon(
                                        widget.icon,
                                        size: 44,
                                        color: widget.tone.colorFor(isDark),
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
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One confetti piece — the HTML `showFx` burst, exactly:
/// 8×13px, radius 2, one of 5 colours, falling 340px in 1.5s
/// with cubic-bezier(.2,.7,.4,1) easing, rotating 0→560deg
/// and fading 1→0. [progress] is the linear 0..1 fall progress.
class _FxConfettiPiece extends StatelessWidget {
  const _FxConfettiPiece({
    required this.progress,
    required this.left,
    required this.color,
  });

  final double progress;
  final double left;
  final Color color;

  static const Cubic _fallCurve = Cubic(0.2, 0.7, 0.4, 1);

  @override
  Widget build(BuildContext context) {
    final eased = _fallCurve.transform(progress);
    return Positioned(
      left: left * 300,
      top: -12 + eased * 340,
      child: Opacity(
        opacity: 1 - eased,
        child: Transform.rotate(
          angle: eased * 560 * 3.14159 / 180,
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

class _FxRingPainter extends CustomPainter {
  _FxRingPainter({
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
    // HTML .fx ring: r=42, stroke-width 6.
    final radius = size.width / 2 - 6;
    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawCircle(center, radius, track);
    final prog = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -1.5708,
      6.2832 * progress,
      false,
      prog,
    );
  }

  @override
  bool shouldRepaint(_FxRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Whether the app's overlay effects are on for [context]'s provider scope.
///
/// The Appearance screen's «تقليل التأثيرات» switch flips
/// [blurEffectsProvider]. With effects off the toast draws **flat** — no drop
/// shadow, and a plain short fade instead of the spring — which is what a weak
/// device needs. Falls back to `true` when there is no `ProviderScope` above
/// (the startup and error screens).
///
/// The app draws **no** `BackdropFilter` anywhere. The toast used to carry a
/// reduced sigma-5 blur under an **opaque** card: invisible, and a layer on
/// every frame of its entrance — one of the places a GPU painted a black
/// rectangle (owner's report, 2026-12-12).
bool _effectsEnabled(BuildContext context) {
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    return container.read(blurEffectsProvider);
  } on Object {
    return true;
  }
}

/// A dialog route whose dim is the ROUTE's barrier, not a box drawn inside the
/// scaled page. That is what makes the scrim fade in and out as one piece: the
/// old inner scrim scaled down with the card, so cancelling looked like the
/// black dim "shrank inside" the screen.
class _KhatwaDialogRoute<T> extends RawDialogRoute<T> {
  _KhatwaDialogRoute({
    required RoutePageBuilder pageBuilder,
    required Color barrierColor,
    required String barrierLabel,
    super.transitionBuilder,
  }) : super(
         // Every dialog page gets a transparency `Material`. Without one a
         // `Text` inherits Flutter's `WidgetsApp._errorTextStyle` — yellow,
         // monospace, and **double-underlined** — which is exactly the «two
         // yellow lines under the text» the owner reported (2026-12-12). The
         // transparency Material also gives the page a real default text style
         // and paints nothing of its own.
         pageBuilder: (context, animation, secondaryAnimation) => Material(
           type: MaterialType.transparency,
           child: pageBuilder(context, animation, secondaryAnimation),
         ),
         barrierDismissible: true,
         barrierColor: barrierColor,
         barrierLabel: barrierLabel,
         transitionDuration: const Duration(milliseconds: 200),
       );

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 160);
}

/// Opens a centred card dialog — the app's one way to raise a plain window.
///
/// The same route the confirmation uses, minus the confirmation: a
/// transparency `Material` around the page (without one every `Text` inherits
/// Flutter's yellow double-underlined error style), centred, lifted clear of an
/// open keyboard, over the route's own plain dim — so `barrierDismissible`
/// works and the dim never flashes (see [showKhatwaConfirm]).
///
/// [barrierLabel] is what a screen reader calls the way out when the window is
/// dismissible.
Future<T?> showKhatwaDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? barrierLabel,
  bool barrierDismissible = true,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    // Light mode gets a clearly lighter dim than dark: a heavy black scrim over
    // a light page reads as a black screen.
    barrierColor: isDark ? const Color(0x9905140F) : const Color(0x5905140F),
    builder: (dialogContext) => Material(
      type: MaterialType.transparency,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(dialogContext).bottom,
        ),
        child: Center(child: builder(dialogContext)),
      ),
    ),
  );
}

/// The app's dialog card: a medallion, a title, one warm sentence, the content,
/// and an optional close control — the family every window shares.
///
/// It reads its tones from the **theme** (`cardColor`, `darkInk`/`lightInk`,
/// `darkMuted`/`lightMuted`, `darkSoft`/`lightSoft`, the emerald pair), so a
/// window is correct in day and night without a second palette. That is the
/// point of it: the invitation modal used to carry a fixed deep-green ground,
/// which made it the one screen that did not follow the app's own appearance
/// (owner, 2026-12-13).
///
/// The body is a [KhatwaDialogBody] — capped against the height left after an
/// open keyboard, scrolling inside itself — so a small screen or a large text
/// scale grows the scroll instead of painting overflow stripes.
class KhatwaDialogCard extends StatelessWidget {
  /// Creates a dialog card.
  const KhatwaDialogCard({
    required this.icon,
    required this.title,
    required this.child,
    this.subtitle,
    this.onClose,
    this.closeLabel,
    super.key,
  });

  /// The glyph in the emerald medallion.
  final IconData icon;

  /// The window's title.
  final String title;

  /// One sentence under it, when the window needs one.
  final String? subtitle;

  /// Everything under the heading.
  final Widget child;

  /// Called by the close control; null leaves the window without one.
  final VoidCallback? onClose;

  /// What the close control does, for a screen reader.
  final String? closeLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final emerald = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    // The height that is really **left**: the screen minus an open keyboard, so
    // the primary button is never hidden behind the keys.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = (MediaQuery.sizeOf(context).height - keyboard) * 0.88;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 22),
      constraints: const BoxConstraints(maxWidth: 400),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x6105140F),
            blurRadius: 70,
            offset: Offset(0, 30),
          ),
        ],
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: KhatwaDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (onClose != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Material(
                      color: soft,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onClose,
                        child: Semantics(
                          button: true,
                          label: closeLabel,
                          child: Icon(LucideIcons.x, size: 17, color: muted),
                        ),
                      ),
                    ),
                  ),
                ),
              Center(
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: soft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 24, color: emerald),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  height: 1.35,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 5),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.8,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Confirmation: only where actually needed. A square popup in the
/// CENTRE of the screen, with an icon by action type — never a
/// bottom sheet rising from below.
///
/// HTML `.sheet.confirm-modal` + `confirmIn`: centred card
/// (radius 26, 58px medallion, title 19, message 13.5), a snappy 200ms
/// entrance from translateY(18px) scale(.92), over the route's own dim
/// (rgba(5,20,15,.55)).
///
/// The scrim is a **plain dim, never a backdrop blur**: `_KhatwaDialogRoute`
/// does not wrap its barrier in a `BackdropFilter`, because blurring a
/// full-screen barrier while it fades in is what flashed a black rectangle (and
/// cost a `saveLayer` per frame). The dim still fades as one piece with the
/// route, so cancelling never looks like the scrim shrinking into the screen.
Future<bool?> showKhatwaConfirm(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String message,
  required String confirmLabel,
  required String cancelLabel,
  bool danger = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  final isDark = scheme.brightness == Brightness.dark;
  // Dark mode: the medallion icon and the primary button use
  // bright --pri (#4CC5A5) with #07332B text — the HTML dark
  // `.btn.primary` rule — never dark emerald (#0E5A4F) on a dark
  // surface, where it is nearly invisible.
  final accent = danger
      ? KhatwaColors.danger
      : (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald);
  final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
  final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
  return Navigator.of(context).push<bool>(
    _KhatwaDialogRoute<bool>(
      // Light mode gets a clearly lighter dim than dark: a heavy black scrim
      // over a light page reads as a black screen.
      barrierColor: isDark ? const Color(0x9905140F) : const Color(0x5905140F),
      barrierLabel: cancelLabel,
      pageBuilder: (context, animation, secondaryAnimation) {
        return Material(
          type: MaterialType.transparency,
          child: Stack(
            children: <Widget>[
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 22),
                  padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x6105140F),
                        blurRadius: 70,
                        offset: Offset(0, 30),
                      ),
                    ],
                  ),
                  child: KhatwaDialogBody(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 58,
                          height: 58,
                          // HTML: a circle medallion — danger #fdecea,
                          // primary soft.
                          decoration: BoxDecoration(
                            color: danger
                                ? (isDark
                                      ? KhatwaColors.danger.withValues(
                                          alpha: 0.18,
                                        )
                                      : const Color(0xFFFDECEA))
                                : soft,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(icon, size: 27, color: accent),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            fontFamily: AppTheme.fontFamily,
                            decoration: TextDecoration.none,
                          ),
                        ),
                        const SizedBox(height: 7),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 300),
                          child: Text(
                            message,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.9,
                              color: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.color,
                              fontFamily: AppTheme.fontFamily,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: SizedBox(
                                height: 54,
                                child: TextButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(false),
                                  style: TextButton.styleFrom(
                                    backgroundColor: soft,
                                    foregroundColor: ink,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    textStyle: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: AppTheme.fontFamily,
                                    ),
                                  ),
                                  child: Text(cancelLabel),
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: SizedBox(
                                height: 54,
                                child: ElevatedButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(true),
                                  // Flat: no elevation shadow bleeding below.
                                  // HTML: the confirm is emerald (primary)
                                  // or red (danger) — never the theme's
                                  // gold-with-white-text.
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: danger
                                        ? KhatwaColors.danger
                                        : (isDark
                                              ? KhatwaColors.emeraldDark
                                              : KhatwaColors.emerald),
                                    foregroundColor: danger
                                        ? Colors.white
                                        : (isDark
                                              ? const Color(0xFF07332B)
                                              : Colors.white),
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    textStyle: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: AppTheme.fontFamily,
                                    ),
                                  ),
                                  child: Text(confirmLabel),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        // HTML `confirmIn`: from translateY(18px) scale(.92) to rest,
        // 200ms cubic-bezier(.3,1.25,.4,1).
        final curved = CurvedAnimation(
          parent: animation,
          curve: const Cubic(0.3, 1.25, 0.4, 1),
        );
        return FadeTransition(
          opacity: curved,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - curved.value)),
            child: Transform.scale(
              scale: 0.92 + 0.08 * curved.value,
              child: child,
            ),
          ),
        );
      },
    ),
  );
}

/// The route for opening a sub-screen from a tab — HTML `viewUp`:
/// the new view fades in while rising 34px and settling from
/// scale .99, .38s cubic-bezier(.16,1,.3,1). Going back reverses
/// it (300ms slide-down). Used by the router and by screens that
/// push sub-screens (Today → group, create-group, Mushaf reader).
class KhatwaSubRoute<T> extends PageRouteBuilder<T> {
  KhatwaSubRoute({required WidgetBuilder builder})
    : super(
        pageBuilder: (context, animation, _) => builder(context),
        transitionDuration: const Duration(milliseconds: 380),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: const Cubic(0.16, 1, 0.3, 1),
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.04),
                end: Offset.zero,
              ).animate(curved),
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.99, end: 1).animate(curved),
                child: child,
              ),
            ),
          );
        },
      );
}
