import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/repositories/notification_repository.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/push_provider.dart';
import 'package:khatwa/logic/services/device_token_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'notification_provider.g.dart';

/// The notification repository.
@riverpod
NotificationRepository notificationRepository(Ref ref) =>
    NotificationRepository();

/// The local record of the id this device last registered.
@riverpod
DeviceTokenStore deviceTokenStore(Ref ref) =>
    DeviceTokenStore(ref.watch(sharedPreferencesProvider));

/// Registers this device with the server as soon as a user is signed in, so the
/// Phase 1.5 notifications can reach them (PRD §12).
///
/// Resolves to the registration id, or null when Firebase is unavailable. The
/// profile screen watches this as its "are notifications ready?" state; the
/// root `DeviceRegistrar` keeps it alive for the whole session.
@riverpod
class DeviceRegistration extends _$DeviceRegistration {
  @override
  Future<String?> build() async {
    final account = ref.watch(accountUserProvider);
    if (account == null) return null;

    final id = await ref.watch(pushServiceProvider).registrationId();
    if (id == null || id.isEmpty) {
      // Firebase is off (or still starting): report what we registered before.
      return ref.watch(deviceTokenStoreProvider).read();
    }

    await ref.read(notificationRepositoryProvider).registerDevice(id);
    await ref.read(deviceTokenStoreProvider).write(id);
    return id;
  }

  /// Asks for the notification permission and registers again, so the card can
  /// recover when the id was not available at startup.
  Future<void> retry() async {
    await ref.read(pushServiceProvider).requestPermission();
    ref.invalidateSelf();
    await future;
  }
}
