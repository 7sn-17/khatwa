import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/services/reminder_prefs_store.dart';
import 'package:khatwa/logic/services/reminder_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reminder_provider.g.dart';

/// The device-local reminder settings store.
@Riverpod(keepAlive: true)
ReminderPrefsStore reminderPrefsStore(Ref ref) =>
    ReminderPrefsStore(ref.watch(sharedPreferencesProvider));

/// The device's reminder scheduling service.
@Riverpod(keepAlive: true)
ReminderService reminderService(Ref ref) =>
    ReminderService(store: ref.watch(reminderPrefsStoreProvider));

/// The master reminder switch: read from the store, toggled from the
/// sub-screen. Kept alive so the value outlives a screen.
@Riverpod(keepAlive: true)
class ReminderMaster extends _$ReminderMaster {
  @override
  bool build() => ref.watch(reminderPrefsStoreProvider).isMasterEnabled();

  /// Turns reminders on or off and reschedules accordingly.
  Future<void> set(bool enabled) async {
    state = enabled;
    await ref.read(reminderPrefsStoreProvider).setMasterEnabled(enabled);
    final service = ref.read(reminderServiceProvider);
    if (enabled) {
      await service.syncAll();
    } else {
      await service.cancelAll();
    }
  }
}

/// Reschedules this device's reminders once per launch, as soon as a signed-in
/// account is known (Stage C, 4.6).
///
/// Watched from the app root: it rebuilds when the sign-in state changes and
/// does nothing while signed out, so it never needs a timer or a network call.
/// The groups to reschedule come from the device's own store.
///
/// Deliberately *not* kept alive: it depends on [accountUserProvider], which
/// is auto-disposed, and Riverpod forbids a keepAlive provider depending on a
/// non-keepAlive one. The root widget watches it for the app's whole life, so
/// it still runs once per launch.
@riverpod
Future<void> reminderBootstrap(Ref ref) async {
  final account = ref.watch(accountUserProvider);
  if (account == null) return;
  await ref.watch(reminderServiceProvider).syncAll();
}
