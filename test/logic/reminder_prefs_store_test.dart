import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/logic/services/reminder_prefs_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The store is what the scheduler reads, so its defaults are the product's
/// defaults: a member who has never opened the settings screen must still get
/// reminders at the documented times, with every slot and the day-end warning
/// on.
void main() {
  late SharedPreferences prefs;
  late ReminderPrefsStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    store = ReminderPrefsStore(prefs);
  });

  test('the master switch is on before anyone touches it', () {
    expect(store.isMasterEnabled(), isTrue);
  });

  test('a group and each of its slots default to on', () {
    expect(store.isGroupEnabled('g1'), isTrue);
    for (final slot in ReminderSlot.values) {
      expect(store.isSlotEnabled('g1', slot), isTrue, reason: slot.key);
    }
  });

  test('the documented default times are what an untouched device holds', () {
    expect(store.time('g1', ReminderSlot.morning), '06:00');
    expect(store.time('g1', ReminderSlot.afternoon), '16:00');
    expect(store.time('g1', ReminderSlot.evening), '22:00');
  });

  test('the day-end warning can be switched off on its own', () async {
    await store.setSlotEnabled('g1', ReminderSlot.evening, false);

    expect(store.isSlotEnabled('g1', ReminderSlot.evening), isFalse);
    // The other slots are untouched: that is the whole point of a per-slot
    // switch.
    expect(store.isSlotEnabled('g1', ReminderSlot.morning), isTrue);
    expect(store.isSlotEnabled('g1', ReminderSlot.afternoon), isTrue);
  });

  test('one group\'s switches never reach another group', () async {
    await store.setSlotEnabled('g1', ReminderSlot.evening, false);
    await store.setGroupEnabled('g1', false);

    expect(store.isSlotEnabled('g2', ReminderSlot.evening), isTrue);
    expect(store.isGroupEnabled('g2'), isTrue);
  });

  test('the day-end slot keeps the band the product allows', () {
    final evening = ReminderSlot.evening;
    expect(evening.defaultTime, '22:00');
    expect(evening.minTime, '21:30');
    expect(evening.maxTime, '23:00');
  });

  test('a group is remembered so a cold start can reschedule it', () async {
    await store.setSlotEnabled('g7', ReminderSlot.morning, true);

    expect(store.knownGroupIds(), contains('g7'));
  });

  test('signing out forgets every reminder this device held', () async {
    await store.setMasterEnabled(false);
    await store.setGroupEnabled('g1', false);
    await store.setSlotEnabled('g1', ReminderSlot.evening, false);
    await store.setTime('g1', ReminderSlot.evening, '22:30');
    await store.setCompletedOn('g1', '2026-03-10');
    await store.setBatteryNoteDismissed(true);

    await store.clearAll();

    expect(store.isMasterEnabled(), isTrue);
    expect(store.isGroupEnabled('g1'), isTrue);
    expect(store.isSlotEnabled('g1', ReminderSlot.evening), isTrue);
    expect(store.time('g1', ReminderSlot.evening), '22:00');
    expect(store.completedOn('g1'), isNull);
    expect(store.batteryNoteDismissed(), isFalse);
    expect(store.knownGroupIds(), isEmpty);
  });
}
