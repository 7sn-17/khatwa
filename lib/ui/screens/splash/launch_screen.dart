import 'dart:math' as math;
import 'dart:typed_data' show Float64List;
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/splash/khatwa_wordmark.dart';
import 'package:material_ui/material_ui.dart';

/// The brand gold used by the tagline.
const Color _gold = Color(0xFFE7C26E);

/// The warm white the name starts in, before it settles to plain white.
const Color _warmWhite = Color(0xFFFFF6E2);

/// The branded launch app shown while `AppBootstrap` runs.
///
/// Startup (`.env`, storage, Supabase, Firebase) can take a moment, and the
/// native launch frame is already the app's brand ground, so this replaces the
/// old bare spinner with a designed screen that matches the app. It never
/// blocks a failure — a critical startup failure still swaps to
/// `StartupErrorScreen` underneath.
class LaunchApp extends StatelessWidget {
  /// Creates the launch app.
  const LaunchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      // The mushaf pages were tuned on a ~392.73 x 800.73 phone; every screen
      // scales from that. Same as [KhatwaApp].
      designSize: const Size(392.73, 800.73),
      splitScreenMode: true,
      builder: (context, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const LaunchScreen(),
      ),
    );
  }
}

/// The launch screen itself.
///
/// The ground is a **flat** [KhatwaColors.hero] and it MUST stay equal to the
/// native launch ground (`splash_background`, generated as `HERO` by
/// `tool/generate_brand_assets.mjs`). Any gradient or tint on the ground would
/// make the native -> Flutter handoff visibly change, so the only light here
/// is a very faint halo that fades in *after* the first frame.
///
/// That first frame is the flat ground and **nothing else** — every layer
/// starts at zero opacity — which is what makes the handoff invisible: the
/// native frame is exactly that same flat ground. It is also why nothing may be
/// drawn natively inside it (an icon there would have to flash away as this
/// sequence starts from nothing).
///
/// One controller drives the whole sequence (about 2.5 s):
///
/// 1. the app icon rises into place,
/// 2. the name «خطوة» melts into view from right to left through a very soft
///    edge, from a faint warm white to plain white, its dots arriving as the
///    reveal reaches their letter,
/// 3. the tagline follows in two beats.
///
/// The sequence is presentation only: startup never waits for it. The moment
/// the auth/prefs work is done the app hands over, however far in the sequence
/// has got (and a reader with reduce-motion on gets its end state at once).
class LaunchScreen extends StatefulWidget {
  /// Creates the launch screen.
  const LaunchScreen({super.key});

  @override
  State<LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends State<LaunchScreen>
    with SingleTickerProviderStateMixin {
  /// Total length of the sequence, in seconds.
  static const double _total = 2.5;

  static const Cubic _pop = Cubic(0.2, 0.8, 0.2, 1);

  /// Width of the name on screen, in logical pixels.
  late final double _nameWidth = 200.w;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_total * 1000).round()),
  );

  // The wordmark is parsed once and scaled to its on-screen size once, so a
  // frame only paints.
  late final double _scale = _nameWidth / KhatwaWordmark.width;
  late final Float64List _matrix = Float64List.fromList(<double>[
    _scale, 0, 0, 0, //
    0, _scale, 0, 0, //
    0, 0, 1, 0, //
    0, 0, 0, 1, //
  ]);
  late final Path _body = KhatwaWordmark.body().transform(_matrix);
  late final List<_Dot> _dots = KhatwaWordmark.dots()
      .map(
        (dot) => _Dot(
          path: dot.path.transform(_matrix),
          center: dot.center * _scale,
          delay: _dotDelay(dot.center.dx),
        ),
      )
      .toList();

  bool _started = false;

  /// When the reveal reaches a dot's letter, in seconds.
  static double _dotDelay(double x) {
    const span = KhatwaWordmark.width + _PaintedName.softness;
    final f = (span - x) / span;
    return 0.45 + 1.15 * math.pow(f, 1.15).toDouble() - 0.15;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Progress (0..1, eased) of the step that starts at [start] seconds and
  /// lasts [duration] seconds.
  double _step(double start, double duration, Curve curve) {
    final raw = (_controller.value * _total - start) / duration;
    return curve.transform(raw.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The hero is dark emerald, so the status-bar icons must be light.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: KhatwaColors.hero,
        body: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Stack(
              children: <Widget>[
                _halo(),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _icon(),
                      SizedBox(height: 14.h),
                      _name(l10n.appName),
                      SizedBox(height: 2.h),
                      _tagline(l10n),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// A very faint light behind the icon, fading in after the first frame.
  Widget _halo() {
    final p = _step(0.1, 1.2, Curves.easeOut);
    return Positioned.fill(
      child: IgnorePointer(
        child: Align(
          child: Transform.translate(
            offset: const Offset(0, -60),
            child: Opacity(
              opacity: p,
              child: SizedBox(
                width: 380.w,
                height: 380.w,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: <Color>[Color(0x17FFFFFF), Color(0x00FFFFFF)],
                      stops: <double>[0, 0.68],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The app icon, rising into place.
  Widget _icon() {
    final p = _step(0.1, 0.7, _pop);
    return Opacity(
      opacity: p,
      child: Transform.translate(
        offset: Offset(0, 12 * (1 - p)),
        child: Transform.scale(
          scale: 0.9 + 0.1 * p,
          child: Container(
            width: 132.w,
            height: 132.w,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32.w),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 40,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32.w),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.asset(
              'assets/icon/app_icon.png',
              width: 132.w,
              height: 132.w,
              fit: BoxFit.cover,
              cacheWidth: 400,
            ),
          ),
        ),
      ),
    );
  }

  /// The name, melting in from right to left.
  Widget _name(String label) {
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(
              _nameWidth,
              _nameWidth * KhatwaWordmark.height / KhatwaWordmark.width,
            ),
            painter: _NamePainter(
              name: _PaintedName(
                body: _body,
                dots: _dots,
                scale: _scale,
                reveal: _step(0.45, 1.15, const Cubic(0.45, 0.05, 0.25, 1)),
                arrival: _step(0.40, 1.5, const Cubic(0.3, 0.1, 0.2, 1)),
                warmth: _step(0.45, 1.5, Curves.easeOut),
                seconds: _controller.value * _total,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The tagline, in two beats: «خطوة صغيرة..» then «تبني عادة عظيمة».
  Widget _tagline(AppLocalizations l10n) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 24.w),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.rtl,
          children: <Widget>[
            _beat(l10n.launchTaglineLead, 1.45),
            SizedBox(width: 7.w),
            _beat(l10n.launchTaglineTrail, 1.9),
          ],
        ),
      ),
    );
  }

  Widget _beat(String text, double start) {
    final p = _step(start, 0.6, _pop);
    final blur = 4 * (1 - p);
    return Opacity(
      opacity: p,
      child: Transform.translate(
        offset: Offset(0, 8 * (1 - p)),
        child: ImageFiltered(
          enabled: blur > 0.05,
          imageFilter: ImageFilter.blur(
            sigmaX: blur,
            sigmaY: blur,
            tileMode: TileMode.decal,
          ),
          child: Text(
            text,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 17.sp,
              fontWeight: FontWeight.w500,
              height: 1.4,
              color: _gold,
            ),
          ),
        ),
      ),
    );
  }
}

/// A dot already scaled to its on-screen size.
class _Dot {
  const _Dot({required this.path, required this.center, required this.delay});

  final Path path;
  final Offset center;

  /// Seconds after the start when the dot begins to appear.
  final double delay;
}

/// Everything the painter needs for one frame of the name.
class _PaintedName {
  const _PaintedName({
    required this.body,
    required this.dots,
    required this.scale,
    required this.reveal,
    required this.arrival,
    required this.warmth,
    required this.seconds,
  });

  /// How wide the soft edge of the reveal is, in wordmark units.
  static const double softness = 720;

  final Path body;
  final List<_Dot> dots;
  final double scale;

  /// 0..1: how far the soft edge has travelled from right to left.
  final double reveal;

  /// 0..1: fade, blur and rise of the whole name.
  final double arrival;

  /// 0..1: warm white settling to white.
  final double warmth;

  /// Seconds since the sequence began.
  final double seconds;
}

class _NamePainter extends CustomPainter {
  const _NamePainter({required this.name});

  final _PaintedName name;

  @override
  void paint(Canvas canvas, Size size) {
    final arrival = name.arrival;
    if (arrival <= 0) return;

    final layer = (Offset.zero & size).inflate(24);
    final blur = 4 * (1 - arrival);
    final arrivalPaint = Paint()
      ..color = Colors.white.withValues(alpha: arrival);
    if (blur > 0.05) {
      arrivalPaint.imageFilter = ImageFilter.blur(
        sigmaX: blur,
        sigmaY: blur,
        tileMode: TileMode.decal,
      );
    }
    final edge = _PaintedName.softness * name.scale;
    final span = size.width + edge;
    final left = size.width - name.reveal * span;

    // One cascade, in one order: rise by a few pixels while arriving, fade and
    // sharpen the whole name out of a light blur (the outer saveLayer), then
    // show the letters through a very soft edge that moves right to left (the
    // inner one, closed by this restore). The two saveLayers stack
    // outermost-first.
    canvas
      ..translate(0, 8 * (1 - arrival))
      ..saveLayer(layer, arrivalPaint)
      ..saveLayer(layer, Paint())
      ..drawPath(
        name.body,
        Paint()..color = Color.lerp(_warmWhite, Colors.white, name.warmth)!,
      )
      ..drawRect(
        layer,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = const LinearGradient(
            colors: <Color>[
              Color(0x00FFFFFF),
              Color(0x55FFFFFF),
              Color(0xFFFFFFFF),
            ],
            stops: <double>[0, 0.5, 1],
          ).createShader(Rect.fromLTWH(left, 0, edge, size.height)),
      )
      ..restore();

    // Each dot arrives as the reveal reaches its letter.
    for (final dot in name.dots) {
      final raw = ((name.seconds - dot.delay) / 0.5).clamp(0.0, 1.0);
      if (raw <= 0) continue;
      final p = Curves.easeOut.transform(raw);
      canvas
        ..save()
        ..translate(dot.center.dx, dot.center.dy)
        ..scale(0.5 + 0.5 * p)
        ..translate(-dot.center.dx, -dot.center.dy)
        ..drawPath(dot.path, Paint()..color = Colors.white.withValues(alpha: p))
        ..restore();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_NamePainter oldDelegate) =>
      oldDelegate.name.seconds != name.seconds;
}
