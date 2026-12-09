// Arabic UI copy and long layout expressions exceed 80 columns by design,
// and closure parameter types are inferred from the provider types.
// ignore_for_file: lines_longer_than_80_chars, avoid_types_on_closure_parameters, cascade_invocations
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Sign-in, in the approved language: the emerald hero, the gold rule, and the
/// official Google button. The prototype starts on اليوم and has no login, so
/// this screen is designed from the same tokens rather than invented.
class LoginScreen extends ConsumerStatefulWidget {
  /// Creates the sign-in screen.
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);

    ref.listen(accountUserProvider, (previous, next) {
      if (next != null) context.go('/');
    });

    return Scaffold(
      backgroundColor: t.hero,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: <Color>[Color(0xFF0E4F45), Color(0xFF0A3A33)],
          ),
        ),
        child: Stack(
          children: <Widget>[
            PositionedDirectional(
              end: -44.w,
              top: -44.w,
              child: Container(
                width: 150.w,
                height: 150.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                    width: 26.w,
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: 28.w,
                    vertical: 24.h,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          padding: EdgeInsets.all(3.w),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(30.r),
                            border: Border.all(
                              color: t.gold2.withValues(alpha: 0.55),
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(27.r),
                            child: Image.asset(
                              'assets/icon/app_icon.png',
                              width: 104.w,
                              height: 104.w,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        SizedBox(height: 26.h),
                        Text(
                          l10n.appTitle,
                          style: TextStyle(
                            fontSize: 40.sp,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.05,
                          ),
                        ),
                        SizedBox(height: 10.h),
                        Text(
                          l10n.loginTagline,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            color: const Color(0xFFCFE6DA),
                            height: 1.7,
                          ),
                        ),
                        SizedBox(height: 18.h),
                        const _GoldRule(),
                        SizedBox(height: 40.h),
                        _GoogleButton(
                          busy: _busy,
                          onPressed: _busy ? null : () => unawaited(_signIn()),
                          label: l10n.loginWithGoogle,
                        ),
                        if (_error != null) ...<Widget>[
                          SizedBox(height: 16.h),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.sp,
                              color: const Color(0xFFFFD9D2),
                              height: 1.5,
                            ),
                          ),
                        ],
                        SizedBox(height: 18.h),
                        Text(
                          l10n.loginHint,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5.sp,
                            color: const Color(0x99CFE6DA),
                            height: 1.7,
                          ),
                        ),
                      ],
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

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
    } on Object {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).loginFailed);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _GoldRule extends StatelessWidget {
  const _GoldRule();

  @override
  Widget build(BuildContext context) {
    final gold = KhatwaTokens.of(context).gold2;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(width: 46.w, height: 1, color: gold.withValues(alpha: 0.45)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 8.w),
          child: Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: 6.w,
              height: 6.w,
              color: gold.withValues(alpha: 0.9),
            ),
          ),
        ),
        Container(width: 46.w, height: 1, color: gold.withValues(alpha: 0.45)),
      ],
    );
  }
}

/// The official Google button: white surface, hairline, the four-colour G and
/// the label. The mark is drawn from the brand's own vector paths.
class _GoogleButton extends StatelessWidget {
  const _GoogleButton({
    required this.busy,
    required this.onPressed,
    required this.label,
  });

  final bool busy;
  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return SizedBox(
      width: double.infinity,
      height: 56.h,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14.r),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(14.r),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14.r),
              border: Border.all(color: t.line),
            ),
            child: Center(
              child: busy
                  ? SizedBox(
                      width: 20.w,
                      height: 20.w,
                      child: const CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        CustomPaint(
                          size: Size.square(22.w),
                          painter: _GoogleGPainter(),
                        ),
                        SizedBox(width: 12.w),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1F1F1F),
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

/// The Google "G", from the brand's official 48×48 vector paths.
class _GoogleGPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 48;
    canvas.save();
    canvas.scale(scale);

    final blue = Path()
      ..moveTo(45.12, 24.5)
      ..cubicTo(45.12, 22.94, 44.98, 21.44, 44.72, 20)
      ..lineTo(24, 20)
      ..lineTo(24, 28.51)
      ..lineTo(35.84, 28.51)
      ..cubicTo(35.33, 31.26, 33.78, 33.59, 31.45, 35.15)
      ..lineTo(31.45, 40.67)
      ..lineTo(38.56, 40.67)
      ..cubicTo(42.6, 36.44, 45.12, 30.86, 45.12, 24.5)
      ..close();

    final green = Path()
      ..moveTo(24, 46)
      ..cubicTo(29.94, 46, 34.92, 44.03, 38.56, 40.67)
      ..lineTo(31.45, 35.15)
      ..cubicTo(29.48, 36.47, 26.96, 37.25, 24, 37.25)
      ..cubicTo(18.27, 37.25, 13.42, 33.38, 11.69, 28.18)
      ..lineTo(4.34, 28.18)
      ..lineTo(4.34, 33.88)
      ..cubicTo(7.96, 41.07, 15.4, 46, 24, 46)
      ..close();

    final yellow = Path()
      ..moveTo(11.69, 28.18)
      ..cubicTo(11.25, 26.86, 11, 25.45, 11, 24)
      ..cubicTo(11, 22.55, 11.25, 21.14, 11.69, 19.82)
      ..lineTo(11.69, 14.12)
      ..lineTo(4.34, 14.12)
      ..cubicTo(2.85, 17.09, 2, 20.45, 2, 24)
      ..cubicTo(2, 27.55, 2.85, 30.91, 4.34, 33.88)
      ..close();

    final red = Path()
      ..moveTo(24, 10.75)
      ..cubicTo(27.23, 10.75, 30.13, 11.86, 32.41, 14.04)
      ..lineTo(38.72, 7.73)
      ..cubicTo(34.91, 4.18, 29.93, 2, 24, 2)
      ..cubicTo(15.4, 2, 7.96, 6.93, 4.34, 14.12)
      ..lineTo(11.69, 19.82)
      ..cubicTo(13.42, 14.62, 18.27, 10.75, 24, 10.75)
      ..close();

    canvas
      ..drawPath(blue, Paint()..color = const Color(0xFF4285F4))
      ..drawPath(green, Paint()..color = const Color(0xFF34A853))
      ..drawPath(yellow, Paint()..color = const Color(0xFFFBBC05))
      ..drawPath(red, Paint()..color = const Color(0xFFEA4335));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GoogleGPainter oldDelegate) => false;
}
