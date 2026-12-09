import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

// The control's own palette, straight from the prototype. It is
// intentionally identical in both themes — the sky is the metaphor.
const Color _daySkyFrom = Color(0xFFF6E2AC);
const Color _daySkyTo = Color(0xFFEBCB7E);
const Color _nightSkyFrom = Color(0xFF123B30);
const Color _nightSkyTo = Color(0xFF0B241E);
const Color _knobDay = Color(0xFFFFFDF4);
const Color _knobDayGlyph = Color(0xFFB57E1E);
const Color _knobNight = Color(0xFF1C352C);
const Color _knobNightGlyph = Color(0xFFE7C26E);

/// The design's day/night switch: a sun in a warm day sky at rest, sliding
/// into a crescent moon in a dark, starry sky.
///
/// A pure control — it reports the new value and holds no state, so the caller
/// owns the preference (see `theme_mode_controller.dart`). Values are the
/// prototype's own (`72×42` track, `34` knob, `30` travel, `.32s` overshoot).
class DayNightSwitch extends StatefulWidget {
  /// Creates the switch.
  const DayNightSwitch({
    required this.isDark,
    required this.onChanged,
    this.semanticLabel,
    super.key,
  });

  /// Whether night is selected.
  final bool isDark;

  /// Called with the new value when the user flips it.
  final ValueChanged<bool> onChanged;

  /// Accessibility label (the design's "الوضع الليلي").
  final String? semanticLabel;

  @override
  State<DayNightSwitch> createState() => _DayNightSwitchState();
}

class _DayNightSwitchState extends State<DayNightSwitch> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Semantics(
      toggled: widget.isDark,
      label: widget.semanticLabel,
      child: GestureDetector(
        onTap: () => widget.onChanged(!widget.isDark),
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? KhatwaMotion.pressScaleSwitch : 1,
          duration: KhatwaMotion.press,
          child: SizedBox(
            width: 72.w,
            height: 42.w,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // Night sky is the base; the day sky fades over it.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                        colors: <Color>[_nightSkyFrom, _nightSkyTo],
                      ),
                    ),
                  ),
                  AnimatedOpacity(
                    opacity: widget.isDark ? 0 : 1,
                    duration: KhatwaMotion.themeSwitch,
                    curve: Curves.easeInOut,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: AlignmentDirectional.topStart,
                          end: AlignmentDirectional.bottomEnd,
                          colors: <Color>[_daySkyFrom, _daySkyTo],
                        ),
                      ),
                    ),
                  ),
                  // The four stars the prototype paints in the night sky.
                  AnimatedOpacity(
                    opacity: widget.isDark ? 1 : 0,
                    duration: KhatwaMotion.themeSwitch,
                    curve: Curves.easeInOut,
                    child: const _StarField(),
                  ),
                  // Inner shadow along the top edge.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[Color(0x59061E18), Color(0x00061E18)],
                        stops: <double>[0, 0.5],
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.all(4.w),
                    child: AnimatedAlign(
                      alignment: widget.isDark
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutBack,
                      child: _Knob(isDark: widget.isDark, tokens: t),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The sliding knob: a sun by day, a crescent by night.
class _Knob extends StatelessWidget {
  const _Knob({required this.isDark, required this.tokens});

  final bool isDark;
  final KhatwaTokens tokens;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: KhatwaMotion.control,
      curve: Curves.easeInOut,
      width: 34.w,
      height: 34.w,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isDark ? _knobNight : _knobDay,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: isDark ? const Color(0x73000000) : const Color(0x595A3C05),
            blurRadius: 7,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          AnimatedOpacity(
            opacity: isDark ? 0 : 1,
            duration: KhatwaMotion.control,
            child: AnimatedRotation(
              turns: isDark ? 0.14 : 0,
              duration: KhatwaMotion.view,
              child: const Icon(Lu.sun, size: 19.w, color: _knobDayGlyph),
            ),
          ),
          AnimatedOpacity(
            opacity: isDark ? 1 : 0,
            duration: KhatwaMotion.control,
            child: AnimatedRotation(
              turns: isDark ? 0 : -0.14,
              duration: KhatwaMotion.view,
              child: const Icon(Lu.moon, size: 19.w, color: _knobNightGlyph),
            ),
          ),
        ],
      ),
    );
  }
}

/// The prototype's four stars, at its exact coordinates in the `72×42` track.
class _StarField extends StatelessWidget {
  const _StarField();

  static const List<(double, double, double, Color)> _stars =
      <(double, double, double, Color)>[
        (56, 11, 1.6, Color(0xFFF3E3B3)),
        (64, 22, 1.3, Color(0xFFF3E3B3)),
        (50, 27, 1.1, Color(0xFFD8E8DC)),
        (60, 33, 1.2, Color(0xFFD8E8DC)),
      ];

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        for (final (double x, double y, double r, Color color) in _stars)
          Positioned(
            top: y.w - r.w,
            left: x.w - r.w,
            child: Container(
              width: r.w * 2,
              height: r.w * 2,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
      ],
    );
  }
}
