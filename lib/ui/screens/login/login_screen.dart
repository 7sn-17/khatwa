import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Sign-in: the app's first frame, built from the approved design system.
///
/// The prototype starts on the Today screen and therefore has no login, so
/// this screen is designed in the same language rather than invented: the deep
/// emerald hero of the wird card, the gold accent that marks the khatmah, the
/// `18–20` card radius and IBM Plex Sans Arabic. Behaviour is unchanged from
/// PRD §5.1 — one Google button, and the session listener below leaves as soon
/// as a session exists (including a restored one on cold start).
class LoginScreen extends ConsumerStatefulWidget {
  /// Creates a [LoginScreen].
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

    // Once a session exists (including a restored one on cold start), leave.
    ref.listen(accountUserProvider, (previous, next) {
      if (next != null) context.go('/groups');
    });

    return Scaffold(
      backgroundColor: t.hero,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topCenter,
            end: AlignmentDirectional.bottomCenter,
            colors: <Color>[Color(0xFF12594E), Color(0xFF0B3F38)],
          ),
        ),
        child: Stack(
          children: <Widget>[
            // A soft gold glow behind the mark, so the emerald never reads flat.
            Positioned(
              top: -120.h,
              left: -80.w,
              right: -80.w,
              child: IgnorePointer(
                child: Container(
                  height: 380.h,
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(
                      colors: <Color>[Color(0x33E7C26E), Color(0x00E7C26E)],
                      stops: <double>[0, 1],
                    ),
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
                        _BrandMark(tokens: t),
                        SizedBox(height: 26.h),
                        Text(
                          l10n.appTitle,
                          style: TextStyle(
                            fontSize: 40.sp,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.05,
                            letterSpacing: 0.5,
                          ),
                        ),
                        SizedBox(height: 10.h),
                        Text(
                          l10n.loginTagline,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            color: const Color(0xCCE9F3EF),
                            height: 1.6,
                          ),
                        ),
                        SizedBox(height: 18.h),
                        const _GoldRule(),
                        SizedBox(height: 40.h),
                        _GoogleButton(
                          busy: _busy,
                          onPressed: _busy ? null : () => unawaited(_signIn()),
                          label: l10n.loginWithGoogle,
                          tokens: t,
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
                            color: const Color(0x99E9F3EF),
                            height: 1.6,
                          ),
                        ),
                        SizedBox(height: 12.h),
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
      // Native Google picker. Navigation happens through the accountUser
      // listener above once the Supabase session exists; a dismissed picker
      // returns false and simply re-enables the button.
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

/// The app icon in a rounded plaque with a gold hairline.
class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.tokens});

  final KhatwaTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30.r),
        border: Border.all(color: tokens.gold2.withValues(alpha: 0.55)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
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
    );
  }
}

/// The gold hairlines with a diamond, echoing the design's ornaments.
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
            angle: 0.785398, // 45°, a diamond rather than a dot.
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

/// The one action: gold on emerald, with a quiet white "G" plaque.
class _GoogleButton extends StatelessWidget {
  const _GoogleButton({
    required this.busy,
    required this.onPressed,
    required this.label,
    required this.tokens,
  });

  final bool busy;
  final VoidCallback? onPressed;
  final String label;
  final KhatwaTokens tokens;

  @override
  Widget build(BuildContext context) {
    final dark = tokens.isDark;
    return SizedBox(
      width: double.infinity,
      height: 56.h,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: tokens.gold,
          foregroundColor: const Color(0xFF231A05),
          disabledBackgroundColor: tokens.gold.withValues(alpha: 0.5),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
          ),
        ),
        child: busy
            ? SizedBox(
                width: 20.w,
                height: 20.w,
                child: const CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFF231A05),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 26.w,
                    height: 26.w,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: dark ? const Color(0xFFF6F9F7) : Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      'G',
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0E5A4F),
                        height: 1,
                      ),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF231A05),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
