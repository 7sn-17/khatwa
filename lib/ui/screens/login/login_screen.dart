import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Minimal login screen. Google only (PRD §5.1).
class LoginScreen extends ConsumerWidget {
  /// Creates a [LoginScreen].
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(authStateChangesProvider, (previous, next) {
      if (next.value?.session != null) context.go('/groups');
    });

    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: FilledButton.icon(
            onPressed: () =>
                unawaited(ref.read(authRepositoryProvider).signInWithGoogle()),
            icon: const Icon(Icons.login),
            label: Text(l10n.loginWithGoogle),
          ),
        ),
      ),
    );
  }
}
