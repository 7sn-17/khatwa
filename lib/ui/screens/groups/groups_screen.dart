import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Placeholder group list. Real data lands in Phase 1.2.
class GroupsScreen extends ConsumerWidget {
  /// Creates a [GroupsScreen].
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
