import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/open_adhkar_provider.dart';
import 'package:khatwa/logic/providers/reminder_provider.dart';
import 'package:khatwa/logic/services/adhkar_reminder_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'adhkar_reminder_provider.g.dart';

/// The device-local adhkar reminder scheduler.
@Riverpod(keepAlive: true)
AdhkarReminderService adhkarReminderService(Ref ref) {
  return AdhkarReminderService(ref.watch(reminderPrefsStoreProvider))
    ..onAdhkarTapped = (categoryKey) =>
        ref.read(openAdhkarProvider.notifier).request(categoryKey);
}

/// The one persisted switch for all three adhkar reminders.
@Riverpod(keepAlive: true)
class AdhkarReminderEnabled extends _$AdhkarReminderEnabled {
  @override
  bool build() =>
      ref.watch(reminderPrefsStoreProvider).isAdhkarReminderEnabled();

  /// Persists the switch and arms/cancels all three reminders together.
  Future<void> set(bool enabled) async {
    state = enabled;
    await ref
        .read(reminderPrefsStoreProvider)
        .setAdhkarReminderEnabled(enabled);
    final service = ref.read(adhkarReminderServiceProvider);
    if (enabled) {
      await service.sync();
    } else {
      await service.cancelAll();
    }
  }
}

/// Arms the adhkar reminders once per launch for a signed-in member.
///
/// Deliberately independent of groups and the network: the schedule is local,
/// fixed, and works fully offline.
@riverpod
Future<void> adhkarReminderBootstrap(Ref ref) async {
  final account = ref.watch(accountUserProvider);
  if (account == null) return;
  await ref.watch(adhkarReminderServiceProvider).sync();
}
