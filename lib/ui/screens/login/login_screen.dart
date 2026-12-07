import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Minimal login screen. Google only (PRD §5.1).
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

    // Once a session exists (including a restored one on cold start), leave.
    ref.listen(accountUserProvider, (previous, next) {
      if (next != null) context.go('/groups');
    });

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: FilledButton.icon(
            onPressed: _busy ? null : () => unawaited(_signIn()),
            icon: const Icon(Icons.login),
            label: Text(l10n.loginWithGoogle),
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
