import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The animated cold-start splash.
///
/// A short, self-contained intro: "خطوة" is written right-to-left by a golden
/// nib, the tagline settles underneath, and a slim daily-wird rail fills at the
/// foot. `AppBootstrap` shows it while startup runs and drops it the moment the
/// intro has played, so the animation overlaps the boot work instead of adding
/// a fixed delay.
///
/// There is deliberately no logo here — the brand mark belongs to the launcher
/// icon. This is presentation only, with no business logic, and is expected to
/// be revisited with the rest of the UI (see `AGENTS.md`).
class BrandSplash extends StatelessWidget {
  /// Creates a [BrandSplash] that calls [onFinished] once the intro is done.
  const BrandSplash({required this.onFinished, super.key});

  /// Called after the intro animation has played.
  final VoidCallback onFinished;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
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
      home: _SplashScene(onFinished: onFinished),
    );
  }
}

/// The two grounds the intro can run on. The light ground is the brand sand;
/// the dark one keeps a night reader from a bright flash.
class _Palette {
  const _Palette({
    required this.top,
    required this.bottom,
    required this.glow,
    required this.ink,
    required this.muted,
    required this.track,
    required this.marker,
  });

  final Color top;
  final Color bottom;
  final Color glow;
  final Color ink;
  final Color muted;
  final Color track;
  final Color marker;
}

const _dayPalette = _Palette(
  top: Color(0xFFFBF6EA),
  bottom: Color(0xFFEFE3C8),
  glow: Color(0x59FFFFFF),
  ink: Color(0xFF1C4A3B),
  muted: Color(0xFF6E7A6F),
  track: Color(0xFFE1D6BB),
  marker: Color(0xFFC9A24B),
);

const _nightPalette = _Palette(
  top: Color(0xFF1D1811),
  bottom: Color(0xFF120E08),
  glow: Color(0x22FFE9B8),
  ink: Color(0xFFEDE3CF),
  muted: Color(0xFF9A8F7B),
  track: Color(0xFF2A2318),
  marker: Color(0xFFD8B25E),
);

class _SplashScene extends StatefulWidget {
  const _SplashScene({required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<_SplashScene> createState() => _SplashSceneState();
}

class _SplashSceneState extends State<_SplashScene>
    with SingleTickerProviderStateMixin {
  static const Duration _introDuration = Duration(milliseconds: 2400);

  late final AnimationController _intro;
  bool _notified = false;

  @override
  void initState() {
    super.initState();
    _intro = AnimationController(vsync: this, duration: _introDuration)
      ..addStatusListener(_handleStatus)
      ..forward();
  }

  void _handleStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _notified) return;
    _notified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  /// Normalised progress of one beat inside the whole intro, eased.
  static double _beat(double t, double begin, double end, Curve curve) {
    final raw = ((t - begin) / (end - begin)).clamp(0.0, 1.0);
    return curve.transform(raw);
  }

  @override
  Widget build(BuildContext context) {
    final isNight = Theme.of(context).brightness == Brightness.dark;
    final palette = isNight ? _nightPalette : _dayPalette;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: palette.bottom,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [palette.top, palette.bottom],
          ),
        ),
        child: SafeArea(
          child: AnimatedBuilder(
            animation: _intro,
            builder: (context, _) {
              final t = _intro.value;
              final word = _beat(t, 0.08, 0.72, Curves.easeInOut);
              final tagline = _beat(t, 0.62, 0.94, Curves.easeOut);
              final rail = _beat(t, 0.5, 1, Curves.easeOutCubic);

              return Column(
                children: [
                  const Spacer(flex: 5),
                  _WrittenWord(
                    text: l10n.appTitle,
                    progress: word,
                    color: palette.ink,
                    nib: palette.marker,
                    glow: palette.glow,
                  ),
                  const SizedBox(height: 18),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Opacity(
                      opacity: tagline,
                      child: Transform.translate(
                        offset: Offset(0, (1 - tagline) * 10),
                        child: Text(
                          l10n.splashTagline,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.5,
                            letterSpacing: 0.4,
                            color: palette.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Spacer(flex: 5),
                  _SplashRail(
                    progress: rail,
                    track: palette.track,
                    marker: palette.marker,
                  ),
                  const SizedBox(height: 56),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Writes [text] right-to-left: the revealed part is opaque and a feather
/// trails the boundary, with a golden nib riding the writing front.
class _WrittenWord extends StatelessWidget {
  const _WrittenWord({
    required this.text,
    required this.progress,
    required this.color,
    required this.nib,
    required this.glow,
  });

  final String text;
  final double progress;
  final Color color;
  final Color nib;
  final Color glow;

  static const double _width = 208;
  static const double _height = 92;
  static const double _fontSize = 66;
  static const double _feather = 0.06;

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    final transparent = color.withValues(alpha: 0);
    final colors = t <= 0
        ? <Color>[transparent, transparent, transparent, transparent]
        : t >= 1
        ? <Color>[color, color, color, color]
        : <Color>[color, color, transparent, transparent];
    final stops = <double>[
      0,
      (t - _feather).clamp(0.0, 1.0),
      (t + _feather).clamp(0.0, 1.0),
      1,
    ];
    final showNib = t > 0.03 && t < 0.97;
    final edge = _width * (1 - t);

    return SizedBox(
      width: _width,
      height: _height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (showNib)
            Positioned(
              left: edge - 24,
              top: _height * 0.5 - 24,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [glow, glow.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => LinearGradient(
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
              colors: colors,
              stops: stops,
            ).createShader(rect),
            child: SizedBox(
              width: _width,
              height: _height,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    text,
                    maxLines: 1,
                    softWrap: false,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontSize: _fontSize,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      color: color,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (showNib)
            Positioned(
              left: edge - 4,
              top: _height * 0.5,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: nib,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: nib.withValues(alpha: 0.55),
                      blurRadius: 12,
                      spreadRadius: 2,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A slim rail with a gold marker — a quiet echo of the khatmah progress rail.
class _SplashRail extends StatelessWidget {
  const _SplashRail({
    required this.progress,
    required this.track,
    required this.marker,
  });

  final double progress;
  final Color track;
  final Color marker;

  @override
  Widget build(BuildContext context) {
    final t = Curves.easeOutCubic.transform(progress.clamp(0.0, 1.0));
    return SizedBox(
      width: 168,
      height: 12,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final filled = width * t;
          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 4,
                width: width,
                decoration: BoxDecoration(
                  color: track,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Container(
                height: 4,
                width: filled,
                decoration: BoxDecoration(
                  color: marker,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (t > 0)
                Positioned(
                  left: (filled - 5).clamp(0.0, width - 10),
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: marker,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
