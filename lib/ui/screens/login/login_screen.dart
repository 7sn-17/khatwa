import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Login screen: Google sign-in only.
///
/// Deep emerald hero with the app icon, the wordmark and a small
/// "steps" path, and a sheet that rises from the bottom with the
/// single Google button. Light/dark follows the phone's theme (there
/// is no in-screen switch). Every string comes from the l10n files.
///
/// The [onGoogleSignIn] callback is wired by the caller to the repo's
/// google_sign_in logic; [errorMessage], when given, is shown in a flat
/// box under the button.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.onGoogleSignIn,
    required this.isLoading,
    this.errorMessage,
  });

  final VoidCallback onGoogleSignIn;
  final bool isLoading;

  /// Sign-in failure text from the caller, shown under the button.
  final String? errorMessage;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  /// One-shot entrance timeline.
  late final AnimationController _intro;

  /// Endless ambient loop (24 s). Every loop effect uses a whole number of
  /// cycles inside it so the seam is invisible.
  late final AnimationController _loop;

  late final Animation<double> _logo = _span(0.04, 0.45, Curves.easeOutBack);
  late final Animation<double> _ring = _span(0.30, 0.55, Curves.easeOut);
  late final Animation<double> _word = _span(0.23, 0.58, Curves.easeOutCubic);
  late final Animation<double> _dot = _span(0.44, 0.72, Curves.bounceOut);
  late final Animation<double> _tag = _span(0.40, 0.70, Curves.easeOutCubic);
  late final Animation<double> _steps = _span(0.50, 0.80, Curves.easeOut);
  late final Animation<double> _sheet = _span(0.37, 0.75, Curves.easeOutCubic);
  late final Animation<double> _title = _span(0.62, 0.82, Curves.easeOutCubic);
  late final Animation<double> _intro2 = _span(0.67, 0.87, Curves.easeOutCubic);
  late final Animation<double> _button = _span(0.72, 0.92, Curves.easeOutCubic);
  late final Animation<double> _note = _span(0.80, 1, Curves.easeOutCubic);

  late final TapGestureRecognizer _termsTap;
  late final TapGestureRecognizer _privacyTap;

  Animation<double> _span(double begin, double end, Curve curve) {
    return CurvedAnimation(
      parent: _intro,
      curve: Interval(begin, end, curve: curve),
    );
  }

  @override
  void initState() {
    super.initState();
    _termsTap = TapGestureRecognizer()
      ..onTap = () {
        if (mounted) unawaited(_openLegal(privacy: false));
      };
    _privacyTap = TapGestureRecognizer()
      ..onTap = () {
        if (mounted) unawaited(_openLegal(privacy: true));
      };
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _loop = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _intro.value = 1;
      _loop.stop();
    } else {
      if (!_intro.isAnimating && _intro.value == 0) _intro.forward();
      if (!_loop.isAnimating) _loop.repeat();
    }
  }

  @override
  void dispose() {
    _termsTap.dispose();
    _privacyTap.dispose();
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  Future<void> _openLegal({required bool privacy}) async {
    final english = Localizations.localeOf(context).languageCode == 'en';
    final url = privacy
        ? AppConstants.privacyPolicyUrl(english: english)
        : AppConstants.termsOfUseUrl(english: english);
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  /// Fade + short rise driven by [animation].
  Widget _rise(Animation<double> animation, Widget child, {double dy = 0.3}) {
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset(0, dy),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      backgroundColor: KhatwaColors.hero,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment(-0.6, -1),
            end: Alignment(0.6, 1),
            colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
          ),
        ),
        child: Stack(
          children: <Widget>[
            // Ambient glows + twinkling stars.
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _loop,
                  builder: (context, _) => CustomPaint(
                    painter: _AmbientPainter(progress: _loop.value),
                  ),
                ),
              ),
            ),
            Column(
              children: <Widget>[
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(22.w, 18.h, 22.w, 0),
                    child: _rise(
                      _steps,
                      _HeroChip(text: l10n.loginHeroChip, loop: _loop),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: _buildHero(l10n),
                    ),
                  ),
                ),
                _buildSheet(context, l10n, dark, bottomInset),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHero(AppLocalizations l10n) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // App icon with two rings and a gentle float.
        AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[_intro, _loop]),
          builder: (context, _) {
            final float = math.sin(_loop.value * 2 * math.pi * 5) * 7;
            final breath = 1 + math.sin(_loop.value * 2 * math.pi * 6) * 0.03;
            return Transform.translate(
              offset: Offset(0, float),
              child: SizedBox(
                width: 174.w,
                height: 174.w,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    Opacity(
                      opacity: _ring.value.clamp(0.0, 1.0) * 0.5,
                      child: Transform.scale(
                        scale: breath,
                        child: Container(
                          width: 174.w,
                          height: 174.w,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(52.w),
                            border: Border.all(
                              color: const Color(0x24F0CF86),
                              width: 1.5.w,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Opacity(
                      opacity: _ring.value.clamp(0.0, 1.0),
                      child: Transform.rotate(
                        angle: _loop.value * 2 * math.pi,
                        child: CustomPaint(
                          size: Size(146.w, 146.w),
                          painter: _DashedRRectPainter(
                            color: const Color(0x8CF0CF86),
                            radius: 42.w,
                          ),
                        ),
                      ),
                    ),
                    Opacity(
                      opacity: _logo.value.clamp(0.0, 1.0),
                      child: Transform.rotate(
                        angle: (1 - _logo.value) * -0.21,
                        child: Transform.scale(
                          scale: 0.4 + 0.6 * _logo.value,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(32.w),
                            child: Image.asset(
                              'assets/icon/app_icon.png',
                              width: 118.w,
                              height: 118.w,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 0),
        // Wordmark: «خطوة» rises, the gold full stop drops in.
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _rise(
              _word,
              AnimatedBuilder(
                animation: _word,
                builder: (context, child) {
                  // The word settles in with a small scale, not a blur: a
                  // per-frame `ImageFilter` opens a layer on every frame, and
                  // some GPUs paint those as a black box (owner's report,
                  // 2026-12-12).
                  final t = Curves.easeOut.transform(_word.value);
                  return Transform.scale(
                    scale: 1 + 0.06 * (1 - t),
                    child: child,
                  );
                },
                child: Text(
                  'خطوة',
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 64.sp,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.15,
                  ),
                ),
              ),
              dy: 0.5,
            ),
            AnimatedBuilder(
              animation: _dot,
              builder: (context, child) => Opacity(
                opacity: (_dot.value * 3).clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, -40 * (1 - _dot.value)),
                  child: child,
                ),
              ),
              child: Text(
                '.',
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 64.sp,
                  fontWeight: FontWeight.w700,
                  color: KhatwaColors.gold,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
        _rise(
          _tag,
          Text(
            l10n.loginSmallStep,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 17.sp,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.86),
              height: 1.5,
            ),
          ),
        ),
        SizedBox(height: 22.h),
        // Five dots that light up one after another, like steps.
        FadeTransition(
          opacity: _steps,
          child: AnimatedBuilder(
            animation: _loop,
            builder: (context, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: List<Widget>.generate(5, (i) {
                // 8 cycles per 24 s = one sweep every 3 s.
                final t = (_loop.value * 8 - i * 0.125) % 1.0;
                final lit = t < 0.2
                    ? t / 0.2
                    : t < 0.45
                    ? 1 - (t - 0.2) / 0.25 * 0.5
                    : math.max<double>(0, 0.5 - (t - 0.45) / 0.3 * 0.5);
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5.w),
                  child: Transform.scale(
                    scale: 1 + lit * 0.5,
                    child: Container(
                      width: 9.w,
                      height: 9.w,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color.lerp(
                          Colors.white.withValues(alpha: 0.2),
                          KhatwaColors.gold,
                          lit,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSheet(
    BuildContext context,
    AppLocalizations l10n,
    bool dark,
    double bottomInset,
  ) {
    final ink = dark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = dark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;

    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(_sheet),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: dark ? KhatwaColors.darkCard : Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(34.w)),
        ),
        padding: EdgeInsets.fromLTRB(22.w, 28.h, 22.w, 26.h + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _rise(
              _title,
              Text(
                l10n.loginWelcomeTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  height: 1.4,
                ),
              ),
            ),
            SizedBox(height: 6.h),
            _rise(
              _intro2,
              Text(
                l10n.loginIntro,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 14.sp,
                  color: muted,
                  height: 1.8,
                ),
              ),
            ),
            SizedBox(height: 22.h),
            _rise(_button, _buildGoogleButton(l10n, dark)),
            if (widget.errorMessage != null) ...<Widget>[
              SizedBox(height: 12.h),
              _ErrorBox(message: widget.errorMessage!, dark: dark),
            ],
            SizedBox(height: 16.h),
            _rise(
              _note,
              Text.rich(
                TextSpan(
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 12.5.sp,
                    color: muted,
                    height: 1.7,
                  ),
                  children: <InlineSpan>[
                    TextSpan(text: l10n.loginAgreePrefix),
                    TextSpan(
                      text: l10n.loginTermsOfUse,
                      style: TextStyle(
                        color: dark
                            ? const Color(0xFF7CC4FF)
                            : const Color(0xFF1A66C2),
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                        decorationColor: dark
                            ? const Color(0xFF7CC4FF)
                            : const Color(0xFF1A66C2),
                      ),
                      recognizer: _termsTap,
                    ),
                    TextSpan(text: l10n.loginAgreeAnd),
                    TextSpan(
                      text: l10n.loginPrivacyPolicy,
                      style: TextStyle(
                        color: dark
                            ? const Color(0xFF7CC4FF)
                            : const Color(0xFF1A66C2),
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                        decorationColor: dark
                            ? const Color(0xFF7CC4FF)
                            : const Color(0xFF1A66C2),
                      ),
                      recognizer: _privacyTap,
                    ),
                    const TextSpan(text: '.'),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Light mode: emerald button (white would vanish on the white sheet).
  /// Dark mode: the classic white Google button.
  Widget _buildGoogleButton(AppLocalizations l10n, bool dark) {
    final bg = dark ? Colors.white : KhatwaColors.emerald;
    final fg = dark ? const Color(0xFF1F1F1F) : Colors.white;
    final border = dark ? const Color(0xFFDADCE0) : KhatwaColors.emerald;

    return KhatwaPressScale(
      child: SizedBox(
        height: 58.h,
        child: Material(
          color: bg,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18.w),
            side: BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.isLoading ? null : widget.onGoogleSignIn,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                // Gold shine sweeping across every 4 s (6 cycles / 24 s).
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _loop,
                      builder: (context, _) {
                        final t = (_loop.value * 6) % 1.0;
                        if (t > 0.45) return const SizedBox.shrink();
                        final x = 1.2 - (t / 0.45) * 2.4;
                        return FractionalTranslation(
                          translation: Offset(-x, 0),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: <Color>[
                                  Colors.transparent,
                                  KhatwaColors.gold.withValues(alpha: 0.28),
                                  Colors.transparent,
                                ],
                                stops: const <double>[0.35, 0.5, 0.65],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (widget.isLoading)
                  SizedBox(
                    width: 22.w,
                    height: 22.w,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5.w,
                      color: dark ? KhatwaColors.emerald : Colors.white,
                    ),
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 34.w,
                        height: 34.w,
                        padding: EdgeInsets.all(7.w),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white,
                        ),
                        child: SvgPicture.asset('assets/images/google_g.svg'),
                      ),
                      SizedBox(width: 12.w),
                      Text(
                        l10n.signInWithGoogle,
                        style: TextStyle(
                          fontFamily: AppTheme.fontFamily,
                          fontSize: 16.5.sp,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Gold pulsing dot + eyebrow text at the top of the hero.
class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.text, required this.loop});

  final String text;
  final Animation<double> loop;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        // Gold dot with a ring that expands and fades every 2 s
        // (12 cycles per 24 s loop).
        SizedBox(
          width: 26.w,
          height: 26.w,
          child: AnimatedBuilder(
            animation: loop,
            builder: (context, _) {
              final t = (loop.value * 12) % 1.0;
              final spread = t < 0.7 ? (t / 0.7) * 9.w : 9.w;
              final alpha = t < 0.7 ? 0.6 * (1 - t / 0.7) : 0.0;
              return Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Container(
                    width: 8.w + spread * 2,
                    height: 8.w + spread * 2,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: KhatwaColors.gold.withValues(alpha: alpha),
                    ),
                  ),
                  Container(
                    width: 8.w,
                    height: 8.w,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: KhatwaColors.gold,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Text(
          text,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: KhatwaColors.goldTextDark,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

/// Flat sign-in error box under the button.
class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message, required this.dark});

  final String message;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final color = dark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(12.w),
      ),
      child: Row(
        children: <Widget>[
          Icon(LucideIcons.circleAlert, size: 18.w, color: color),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 13.sp,
                color: color,
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Soft gold / green glows plus twinkling stars behind the hero.
class _AmbientPainter extends CustomPainter {
  _AmbientPainter({required this.progress});

  final double progress;

  static final List<_Star> _stars = () {
    final rnd = math.Random(17);
    return List<_Star>.generate(
      14,
      (_) => _Star(
        rnd.nextDouble(),
        rnd.nextDouble() * 0.55,
        rnd.nextDouble(),
        0.6 + rnd.nextDouble(),
      ),
    );
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final a = math.sin(progress * 2 * math.pi * 2); // slow drift
    final glow1 = Offset(90.w + 20.w * a, 115.h + 25.h * a);
    final glow2 = Offset(
      size.width - 10.w - 20.w * a,
      size.height * 0.7 - 210.h,
    );
    canvas
      ..drawCircle(
        glow1,
        210.w,
        Paint()
          ..shader = const RadialGradient(
            colors: <Color>[Color(0x38F0CF86), Color(0x00F0CF86)],
            stops: <double>[0, 0.65],
          ).createShader(Rect.fromCircle(center: glow1, radius: 210.w)),
      )
      ..drawCircle(
        glow2,
        200.w,
        Paint()
          ..shader = const RadialGradient(
            colors: <Color>[Color(0x2E4CC5A5), Color(0x004CC5A5)],
            stops: <double>[0, 0.65],
          ).createShader(Rect.fromCircle(center: glow2, radius: 200.w)),
      );
    final starPaint = Paint()..color = KhatwaColors.goldTextDark;
    for (final s in _stars) {
      final tw = math.max<double>(
        0,
        math.sin((progress * 6 + s.phase) * 2 * math.pi),
      );
      starPaint.color = KhatwaColors.goldTextDark.withValues(alpha: tw * 0.85);
      canvas.drawCircle(
        Offset(s.x * size.width, s.y * size.height),
        1.5.w * s.scale,
        starPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_AmbientPainter old) => old.progress != progress;
}

class _Star {
  const _Star(this.x, this.y, this.phase, this.scale);

  final double x;
  final double y;
  final double phase;
  final double scale;
}

/// Dashed rounded-square ring around the app icon.
class _DashedRRectPainter extends CustomPainter {
  _DashedRRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5.w;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final metric in path.computeMetrics()) {
      double d = 0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 7.w), paint);
        d += 12.w;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter old) =>
      old.color != color || old.radius != radius;
}
