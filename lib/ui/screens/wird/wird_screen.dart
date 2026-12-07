import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Placeholder today's-wird screen. Wired in Phase 1.3.
class WirdScreen extends ConsumerWidget {
  /// Creates a [WirdScreen] for [groupId].
  const WirdScreen({super.key, required this.groupId});

  /// The group this wird belongs to.
  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.wirdTitle)),
      body: Center(
        child: FilledButton(onPressed: null, child: Text(l10n.markWirdDone)),
      ),
    );
  }
}
