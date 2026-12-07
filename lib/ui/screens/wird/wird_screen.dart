import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';

/// Placeholder today's-wird screen. The "I finished my wird" action is wired in
/// Phase 1.3 and writes through the logic/data layers only.
class WirdScreen extends ConsumerWidget {
  const WirdScreen({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.wirdTitle)),
      body: Center(
        child: FilledButton(
          onPressed: null, // Enabled in Phase 1.3.
          child: Text(l10n.markWirdDone),
        ),
      ),
    );
  }
}
