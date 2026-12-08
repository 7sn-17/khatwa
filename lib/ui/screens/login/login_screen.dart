import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Sign-in screen: a calm brand welcome with the Google button (PRD §5.1).
class LoginScreen extends ConsumerStatefulWidget {
  /// Creates a [LoginScreen].
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;

    // Once a session exists (including a restored one on cold start), leave.
    ref.listen(accountUserProvider, (previous, next) {
      if (next != null) context.go('/groups');
    });

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 32.w, vertical: 24.h),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28.r),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.primary.withValues(alpha: 0.18),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28.r),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 104.r,
                        height: 104.r,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  SizedBox(height: 24.h),
                  Text(
                    l10n.appTitle,
                    style: TextStyle(
                      fontSize: 34.sp,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                      letterSpacing: 1,
                    ),
                  ),
                  SizedBox(height: 10.h),
                  Text(
                    l10n.loginTagline,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: 14.h),
                  SizedBox(
                    width: 140.w,
                    child: _Ornament(color: scheme.tertiary),
                  ),
                  SizedBox(height: 36.h),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => unawaited(_signIn()),
                      icon: _busy
                          ? SizedBox(
                              width: 18.r,
                              height: 18.r,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: scheme.onPrimary,
                              ),
                            )
                          : const Icon(Icons.login),
                      label: Text(l10n.loginWithGoogle),
                    ),
                  ),
                  SizedBox(height: 12.h),
                  Text(
                    l10n.loginHint,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.sp,
                      color: scheme.onSurfaceVariant,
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

  Future<void> _signIn() async {
    setState(() => _busy = true);
    try {
      // Native Google picker. Navigation happens through the accountUser
      // listener below once the Supabase session exists; a dismissed picker
      // returns false and simply re-enables the button.
      await ref.read(authRepositoryProvider).signInWithGoogle();
    } on Object {
      _showError();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).loginFailed)),
      );
  }
}

/// A thin rule with a small diamond, echoing the mushaf surah banner.
class _Ornament extends StatelessWidget {
  const _Ornament({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(height: 1, color: color.withValues(alpha: 0.4)),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 6.w),
          child: Icon(Icons.diamond, size: 8.r, color: color),
        ),
        Expanded(
          child: Container(height: 1, color: color.withValues(alpha: 0.4)),
        ),
      ],
    );
  }
}
