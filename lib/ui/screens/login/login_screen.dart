import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../../../logic/providers/auth_provider.dart';

/// Minimal login screen. Google only (PRD §5.1). The final design is a later
/// phase — keep this simple and replaceable.
class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(authStateChangesProvider, (previous, next) {
      final session = next.value?.session;
      if (session != null) context.go('/groups');
    });

    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: FilledButton.icon(
            onPressed: () =>
                ref.read(authRepositoryProvider).signInWithGoogle(),
            icon: const Icon(Icons.login),
            label: Text(l10n.loginWithGoogle),
          ),
        ),
      ),
    );
  }
}
