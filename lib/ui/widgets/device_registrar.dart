import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/logic/providers/notification_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Registers this device for notifications while a user is signed in (PRD §12)
/// and renders nothing itself.
///
/// Watched from the app root, so the registration happens on sign-in wherever
/// the user lands, and again if the session changes.
class DeviceRegistrar extends ConsumerWidget {
  /// Creates a registrar around [child].
  const DeviceRegistrar({required this.child, super.key});

  /// The rest of the app.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(deviceRegistrationProvider);
    return child;
  }
}
