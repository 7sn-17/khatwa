import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';

/// Placeholder group list. Real data (Phase 1.2) goes through the logic layer —
/// this screen must never call Supabase directly.
class GroupsScreen extends ConsumerWidget {
  const GroupsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.groupsTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.person),
            tooltip: l10n.profileTitle,
            onPressed: () => context.go('/profile'),
          ),
        ],
      ),
      body: Center(child: Text(l10n.groupsEmpty)),
    );
  }
}
