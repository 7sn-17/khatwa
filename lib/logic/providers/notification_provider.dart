import 'dart:async';

import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/repositories/notification_repository.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/push_provider.dart';
import 'package:khatwa/logic/services/device_token_store.dart';
import 'package:khatwa/logic/services/push_service.dart';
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
/// notifications can reach them (PRD §12).
///
/// Resolves to the registered FID, or null when it is not registered (Firebase
/// unavailable, the upload failed, or nobody is signed in). The root
/// `DeviceRegistrar` keeps it alive for the whole session.
///
/// It uploads **twice** on purpose:
///  1. whatever the device already knows, immediately — the FID does not change
///     between launches, and the server's row can be gone (a restore, a wipe, a
///     prune) while the phone still holds the id. Waiting for the plugin here
///     is how the account became unreachable after the 2026-12-12 wipe: the
///     cached id was never re-sent.
///  2. every FID FCM hands over through `onRegistered`, for the rest of the
///     session — FCM calls it on each routine sync and on a rotation, and its
///     guidance is to upload every time rather than trust a local cache.
@riverpod
class DeviceRegistration extends _$DeviceRegistration {
  /// The lifetime subscription to FCM's registration events.
  StreamSubscription<String>? _ids;

  @override
  Future<String?> build() async {
    final account = ref.watch(accountUserProvider);
    await _ids?.cancel();
    _ids = null;
    if (account == null) return null;

    final push = ref.watch(pushServiceProvider);
    _ids = push.registeredIds.listen(
      (id) => unawaited(_upload(push, id)),
      // A stream error is not a reason to take the screen down; the upload
      // attempts below report their own failures.
      onError: (Object _) {},
    );
    ref.onDispose(() {
      unawaited(_ids?.cancel());
    });

    // 1. What this device already knows, without waiting for the plugin.
    final known = ref.watch(deviceTokenStoreProvider).read();
    var ready = known != null && known.isNotEmpty && await _upload(push, known);

    // 2. Then ask FCM, so a rotated (or first) FID wins.
    final id = await push.registrationId();
    if (id != null && id.isNotEmpty) {
      ready = await _upload(push, id) || ready;
      // The card must not claim readiness the server never confirmed.
      return ready ? id : null;
    }
    return ready ? known : null;
  }

  /// Sends [id] to the server and remembers it. Returns whether it landed.
  ///
  /// Never throws: a failed upload is reported (Crashlytics) and retried on the
  /// next launch and on every `onRegistered` event, and the screen shows an
  /// honest "not ready" instead of an error.
  Future<bool> _upload(PushService push, String id) async {
    if (id.isEmpty) return false;
    try {
      await ref.read(notificationRepositoryProvider).registerDevice(id);
      await ref.read(deviceTokenStoreProvider).write(id);
      return true;
    } on Object catch (error, stack) {
      await push.reportFailure(error, stack);
      return false;
    }
  }

  /// Asks for the notification permission and registers again, so the card can
  /// recover when the id was not available at startup.
  Future<void> retry() async {
    await ref.read(pushServiceProvider).requestPermission();
    ref.invalidateSelf();
    await future;
  }
}
