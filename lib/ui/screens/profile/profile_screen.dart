import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Minimal profile screen: name/picture come from Google (PRD §5.2).
class ProfileScreen extends ConsumerWidget {
  /// Creates a [ProfileScreen].
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final user = ref.watch(authStateChangesProvider).value?.session?.user;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileTitle)),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(user?.email ?? ''),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () =>
                  unawaited(ref.read(authRepositoryProvider).signOut()),
              child: Text(l10n.signOut),
            ),
          ],
        ),
      ),
    );
  }
}
