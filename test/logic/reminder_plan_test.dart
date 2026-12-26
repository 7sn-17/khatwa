import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/logic/services/reminder_plan.dart';
import 'package:khatwa/logic/services/reminder_prefs_store.dart';
import 'package:khatwa/logic/services/reminder_service.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// The planner is the whole reason the day-end warning can be trusted: it
/// decides, ahead of time, which reminders a day needs. A fired notification
/// cannot read the wird, so the rule "a finished day is not warned at" has to
/// hold here — it cannot hold anywhere else.
void main() {
  // Initialized **here**, not in `setUpAll`: `getLocation` below runs while
  // `main()` itself is executing, which is before any `setUpAll` callback.
  tzdata.initializeTimeZones();

  final damascus = tz.getLocation('Asia/Damascus');

  tz.TZDateTime at(int year, int month, int day, int hour, int minute) =>
      tz.TZDateTime(damascus, year, month, day, hour, minute);

  String timeOf(ReminderSlot slot) => switch (slot) {
    ReminderSlot.morning => '06:00',
    ReminderSlot.afternoon => '16:00',
    ReminderSlot.evening => '22:00',
  };

  List<ReminderOccurrence> plan({
    required tz.TZDateTime now,
    required bool completedToday,
    bool Function(ReminderSlot slot)? enabled,
  }) => planReminders(
    groupId: 'g1',
    now: now,
    completedToday: completedToday,
    enabled: enabled ?? (_) => true,
    timeOf: timeOf,
  );

  List<String> keys(List<ReminderOccurrence> occurrences) => [
    for (final occurrence in occurrences)
      '${occurrence.day} ${occurrence.slot.key}',
  ];

  test('an unfinished day plans every slot for the next three days', () {
    final occurrences = plan(now: at(2026, 3, 10, 5, 0), completedToday: false);

    expect(occurrences, hasLength(9));
    expect(keys(occurrences), [
      '2026-03-10 morning',
      '2026-03-10 afternoon',
      '2026-03-10 evening',
      '2026-03-11 morning',
      '2026-03-11 afternoon',
      '2026-03-11 evening',
      '2026-03-12 morning',
      '2026-03-12 afternoon',
      '2026-03-12 evening',
    ]);
  });

  test('a finished day is never warned at — today loses both its laters', () {
    final occurrences = plan(now: at(2026, 3, 10, 9, 0), completedToday: true);

    // Today keeps only the morning (already past, so also dropped here) — the
    // point is that no afternoon or day-end warning survives for today…
    final today = reminderDayKey(DateTime(2026, 3, 10));
    expect(
      occurrences.where(
        (occurrence) =>
            occurrence.day == today &&
            kSilencedOnCompletion.contains(occurrence.slot),
      ),
      isEmpty,
    );
    // …while tomorrow and the day after are armed in full.
    expect(occurrences, hasLength(6));
    expect(occurrences.every((occurrence) => occurrence.day != today), isTrue);
  });

  test('the afternoon nudge is planned on every enabled day, per group', () {
    final occurrences = plan(
      now: at(2026, 3, 10, 12, 0),
      completedToday: false,
    );
    final afternoon = occurrences
        .where((occurrence) => occurrence.slot == ReminderSlot.afternoon)
        .toList();

    expect(afternoon, hasLength(3));
    expect(keys(afternoon), [
      '2026-03-10 afternoon',
      '2026-03-11 afternoon',
      '2026-03-12 afternoon',
    ]);
    expect(afternoon.every((occurrence) => occurrence.at.hour == 16), isTrue);
    // A device-wide day-end warning must never swallow the afternoon slot.
    final evening = planDeviceEvening(
      now: at(2026, 3, 10, 12, 0),
      unfinishedGroups: const <String, String>{'g1': '22:00'},
    );
    expect(evening.every((o) => o.slot == ReminderSlot.evening), isTrue);
    expect(afternoon.first.groupId, 'g1');
  });

  test('the day-end warning is dropped once its own time has passed', () {
    final occurrences = plan(
      now: at(2026, 3, 10, 22, 30),
      completedToday: false,
    );

    expect(
      occurrences.any(
        (occurrence) =>
            occurrence.day == '2026-03-10' &&
            occurrence.slot == ReminderSlot.evening,
      ),
      isFalse,
    );
    // Tomorrow's still stands.
    expect(
      occurrences.any(
        (occurrence) =>
            occurrence.day == '2026-03-11' &&
            occurrence.slot == ReminderSlot.evening,
      ),
      isTrue,
    );
  });

  test('an undone day re-arms the day-end warning while time remains', () {
    final occurrences = plan(
      now: at(2026, 3, 10, 21, 0),
      completedToday: false,
    );

    expect(
      occurrences.any(
        (occurrence) =>
            occurrence.day == '2026-03-10' &&
            occurrence.slot == ReminderSlot.evening,
      ),
      isTrue,
    );
  });

  test('no occurrence is ever in the past', () {
    final now = at(2026, 3, 10, 15, 30);
    final occurrences = plan(now: now, completedToday: false);

    expect(occurrences, isNotEmpty);
    for (final occurrence in occurrences) {
      expect(occurrence.at.isAfter(now), isTrue, reason: '$occurrence');
    }
  });

  test('switching one slot off removes it from every day', () {
    final occurrences = plan(
      now: at(2026, 3, 10, 5, 0),
      completedToday: false,
      enabled: (slot) => slot != ReminderSlot.evening,
    );

    expect(occurrences, hasLength(6));
    expect(
      occurrences.every(
        (occurrence) => occurrence.slot != ReminderSlot.evening,
      ),
      isTrue,
    );
  });

  test('occurrences are built in Damascus time, not UTC', () {
    final occurrences = plan(now: at(2026, 3, 10, 5, 0), completedToday: false);

    final morning = occurrences.first;
    expect(morning.at.location, damascus);
    expect(morning.at.hour, 6);
    expect(morning.at.minute, 0);
  });

  test('the day key rolls the month over', () {
    expect(reminderDayKey(DateTime(2026, 1, 31), 1), '2026-02-01');
    expect(reminderDayKey(DateTime(2026, 12, 31), 1), '2027-01-01');
  });

  test('a device with no groups still gets the user-level set', () {
    expect(reminderKeysFor(const []), const ['']);
    expect(reminderKeysFor(const <String>[]), const [kUserReminderKey]);
  });

  test('with groups, only the groups are scheduled — never the user set', () {
    expect(reminderKeysFor(const ['g1', 'g2']), const ['g1', 'g2']);
  });

  test('a fresh install schedules the documented defaults anyway', () {
    // The whole of the A3 rule, end to end: the keys a device must hold, the
    // planner, and the store's own defaults. A master switch that says
    // «مفعّلة» while nothing is armed is the bug this closes.
    final now = at(2026, 3, 10, 5, 0);
    final occurrences = <ReminderOccurrence>[
      for (final key in reminderKeysFor(const []))
        ...planReminders(
          groupId: key,
          now: now,
          completedToday: false,
          enabled: (_) => true,
          timeOf: (slot) => slot.defaultTime,
        ),
    ];

    expect(occurrences, hasLength(9));
    expect(occurrences.first.groupId, kUserReminderKey);
    expect(keys(occurrences).sublist(0, 3), [
      '2026-03-10 morning',
      '2026-03-10 afternoon',
      '2026-03-10 evening',
    ]);
    // The times are the slot defaults the settings screen shows.
    expect(occurrences[0].at.hour, 6);
    expect(occurrences[1].at.hour, 16);
    expect(occurrences[2].at.hour, 22);
  });

  test(
    'two groups share one device-wide 10 PM warning at the earliest time',
    () {
      final now = at(2026, 3, 10, 20, 0);
      final plan = planDeviceEvening(
        now: now,
        unfinishedGroups: const <String, String>{'g1': '22:00', 'g2': '21:30'},
      );
      expect(plan, isNotEmpty);
      expect(plan.every((o) => o.groupId == kDeviceEveningKey), isTrue);
      expect(plan.every((o) => o.slot == ReminderSlot.evening), isTrue);
      expect(plan.first.at.hour, 21);
      expect(plan.first.at.minute, 30);
      // One occurrence per day; the two groups do not double it.
      expect(plan.where((o) => o.day == '2026-03-10').length, 1);
    },
  );

  test(
    'the device-wide warning disappears when no group remains unfinished',
    () {
      final plan = planDeviceEvening(
        now: at(2026, 3, 10, 21, 0),
        unfinishedGroups: const <String, String>{},
      );
      expect(plan, isEmpty);
    },
  );

  test(
    'a notification id is stable per (group, slot, day) and date-scoped',
    () {
      final today = ReminderService.notificationId(
        'g1',
        ReminderSlot.evening,
        '2026-03-10',
      );
      final again = ReminderService.notificationId(
        'g1',
        ReminderSlot.evening,
        '2026-03-10',
      );
      final tomorrow = ReminderService.notificationId(
        'g1',
        ReminderSlot.evening,
        '2026-03-11',
      );

      // Cancelling today's warning must be able to leave tomorrow's standing.
      expect(today, again);
      expect(today, isNot(tomorrow));
      expect(today, greaterThanOrEqualTo(0));
    },
  );

  test('the test notification wears a reserved id', () {
    for (final day in ['2026-03-10', '2026-03-11', '2026-03-12']) {
      for (final slot in ReminderSlot.values) {
        expect(
          ReminderService.notificationId('g1', slot, day),
          isNot(ReminderService.testNotificationId),
        );
      }
    }
  });

  test('evening copy becomes streak-aware before the day ends', () {
    final generic = eveningWarningCopy(personalStreak: 0, groupStreak: 0);
    expect(generic.title, 'أنهِ وردك قبل أن ينتهي اليوم');

    final personal = eveningWarningCopy(personalStreak: 12, groupStreak: 0);
    expect(personal.title, 'سلسلتك في خطر');
    expect(personal.body, contains('12 أيام'));

    final both = eveningWarningCopy(personalStreak: 3, groupStreak: 5);
    expect(both.title, 'سلسلتك في خطر');
    expect(both.body, contains('سلسلة المجموعة'));

    final group = eveningWarningCopy(
      personalStreak: 0,
      groupStreak: 4,
      groupName: 'رفقة الختمة',
    );
    expect(group.title, 'سلسلة المجموعة في خطر');
    expect(group.body, contains('رفقة الختمة'));
  });

  test("the service never sweeps with the plugin's blanket cancelAll", () {
    // A regression guard, not a style note: `_plugin.cancelAll()` removes
    // *every* notification the app posted, including ones that are not ours, so
    // it must never come back. Cancellation goes by the app's own dated ids.
    final source = File('lib/logic/services/reminder_service.dart')
        .readAsStringSync();

    expect(source.contains('_plugin.cancelAll('), isFalse);
    expect(source.contains('matchDateTimeComponents'), isTrue);
    // …and must not be armed as a repeating alarm again either: that is the
    // very thing that warned a finished day. It may only be *named* in a
    // comment, never passed.
    expect(source.contains('matchDateTimeComponents:'), isFalse);
  });
}
