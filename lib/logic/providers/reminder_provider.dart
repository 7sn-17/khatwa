import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/open_today_provider.dart';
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
ReminderService reminderService(Ref ref) {
  // A tapped reminder asks for Today, naming its own group — the same value a
  // tapped **push** writes, so both roads land on the shell's Today tab with
  // the right group selected. The service stays free of the router.
  return ReminderService(ref.watch(reminderPrefsStoreProvider))
    ..onReminderTapped = (groupId) =>
        ref.read(openTodayProvider.notifier).request(groupId: groupId);
}

/// The master reminder switch: read from the store, toggled from the
/// sub-screen. Kept alive so the value outlives a screen.
@Riverpod(keepAlive: true)
class ReminderMaster extends _$ReminderMaster {
  @override
  bool build() => ref.watch(reminderPrefsStoreProvider).isMasterEnabled();

  /// Turns reminders on or off and reschedules accordingly.
  ///
  /// Turning it ON schedules the member's **current** groups, not only the ones
  /// this device has seen: a group joined without ever opening the reminder
  /// screen has no known id yet, and a switch that says «مفعّلة» while nothing
  /// is scheduled would be the kind of lie this screen exists to avoid.
  Future<void> set(bool enabled) async {
    state = enabled;
    await ref.read(reminderPrefsStoreProvider).setMasterEnabled(enabled);
    final service = ref.read(reminderServiceProvider);
    if (!enabled) {
      await service.cancelAll();
      return;
    }
    final groups = await _currentGroups();
    if (groups == null) {
      await service.syncAll();
      return;
    }
    await service.syncAll(
      groupIds: <String>[for (final group in groups) group.id],
      groupStreaks: <String, int>{
        for (final group in groups) group.id: group.streak,
      },
      groupNames: <String, String>{
        for (final group in groups) group.id: group.name,
      },
    );
  }

  /// The member's current groups, or null when they cannot be read right now
  /// (offline), so the store's own known ids are used instead.
  Future<List<({String id, String name, int streak})>?> _currentGroups() async {
    try {
      final groups = await ref.read(myGroupsProvider.future);
      return <({String id, String name, int streak})>[
        for (final group in groups)
          (id: group.id, name: group.name, streak: group.groupStreak ?? 0),
      ];
    } on Object {
      return null;
    }
  }
}

/// Reschedules this device's reminders once per launch, as soon as a signed-in
/// account is known (Stage C, 4.6).
///
/// Watched from the app root: it rebuilds when the sign-in state changes,
/// does nothing while signed out, and reschedules from the group list the app
/// already reads — so it needs no timer and no read of its own.
///
/// Deliberately *not* kept alive: [accountUserProvider] is auto-disposed, and
/// Riverpod forbids a keepAlive provider depending on a non-keepAlive one. The
/// root widget watches it for the app's whole life, so it still runs once per
/// launch.
@riverpod
Future<void> reminderBootstrap(Ref ref) async {
  final account = ref.watch(accountUserProvider);
  if (account == null) return;
  final service = ref.watch(reminderServiceProvider);
  try {
    final groups = await ref.watch(myGroupsProvider.future);
    await service.syncAll(
      groupIds: <String>[for (final group in groups) group.id],
      groupStreaks: <String, int>{
        for (final group in groups) group.id: group.groupStreak ?? 0,
      },
      groupNames: <String, String>{
        for (final group in groups) group.id: group.name,
      },
    );
  } on Object {
    // Offline (or the read failed): reschedule what this device already knows
    // about rather than doing nothing.
    await service.syncAll();
  }
}
