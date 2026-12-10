import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The brand gold used by the tagline and the launch dots.
const Color _gold = Color(0xFFE7C26E);

/// The branded launch app shown while `AppBootstrap` runs.
///
/// Startup (`.env`, storage, Supabase, Firebase) can take a moment, and the
/// native launch frame is already the app's brand ground, so this replaces the
/// old bare spinner with a designed screen that matches the app: the flat
/// emerald hero, the app icon, the name **خطوة** and the tagline, with a soft
/// entrance and a quiet pulse. It never blocks a failure — a critical startup
/// failure still swaps to `StartupErrorScreen` underneath.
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

/// The launch screen itself: flat emerald hero, app icon, name and tagline.
///
/// The background is a **flat** [KhatwaColors.hero] and it MUST stay equal to
/// the native launch ground (`splash_background`, generated as `HERO` by
/// `tool/generate_brand_assets.mjs`). Any gradient or tint here would make the
/// native -> Flutter handoff visibly change — which reads as two screens — so
/// there is deliberately no gradient.
class LaunchScreen extends StatelessWidget {
  /// Creates the launch screen.
  const LaunchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The hero is dark emerald, so the status-bar icons must be light.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: KhatwaColors.hero,
        body: Center(
          // Soft entrance: fade + a small rise, kept short so the brand
          // arrives at once and never feels like a second screen.
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, 12 * (1 - t)),
                child: child,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const _Mark(),
                const SizedBox(height: 26),
                Text(
                  l10n.appName,
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                    color: Colors.white,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.appTagline,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: _gold,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 38),
                const _PulsingDots(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The app icon in a rounded square, lifted by a soft radial glow.
class _Mark extends StatelessWidget {
  const _Mark();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      height: 240,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          // Subtle glow behind the mark, so it reads as lit, not pasted.
          Container(
            width: 240,
            height: 240,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: <Color>[
                  Colors.white.withValues(alpha: 0.12),
                  Colors.white.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          // The app icon, as the launcher shows it.
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.30),
                  blurRadius: 32,
                  offset: const Offset(0, 16),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.asset(
              'assets/icon/app_icon.png',
              width: 112,
              height: 112,
              fit: BoxFit.cover,
            ),
          ),
        ],
      ),
    );
  }
}

/// Three gold dots that pulse in a gentle left-to-right wave.
class _PulsingDots extends StatefulWidget {
  const _PulsingDots();

  @override
  State<_PulsingDots> createState() => _PulsingDotsState();
}

class _PulsingDotsState extends State<_PulsingDots>
    with SingleTickerProviderStateMixin {
  // Overlapping windows, so the dots light in sequence, not all together.
  static const List<Interval> _phases = <Interval>[
    Interval(0, 0.5, curve: Curves.easeInOut),
    Interval(0.25, 0.75, curve: Curves.easeInOut),
    Interval(0.5, 1, curve: Curves.easeInOut),
  ];

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dots = <Widget>[];
    for (var i = 0; i < _phases.length; i++) {
      if (i > 0) dots.add(const SizedBox(width: 10));
      dots.add(
        AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = _phases[i].transform(_controller.value);
            return Opacity(
              opacity: 0.30 + 0.70 * t,
              child: Transform.scale(
                scale: 0.70 + 0.30 * t,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: _gold,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox(width: 9, height: 9),
                ),
              ),
            );
          },
        ),
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: dots);
  }
}
