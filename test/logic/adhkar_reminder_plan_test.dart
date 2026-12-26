import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/logic/services/adhkar_reminder_plan.dart';
import 'package:khatwa/logic/services/adhkar_reminder_service.dart';
import 'package:khatwa/logic/services/push_channel.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Three simple fixed adhkar reminders: morning, evening and sleep, in Damascus
/// wall-clock time, planned as dated one-shots so an offline launch knows
/// exactly what to arm.
void main() {
  tzdata.initializeTimeZones();
  final damascus = tz.getLocation('Asia/Damascus');

  tz.TZDateTime at(int year, int month, int day, int hour, int minute) =>
      tz.TZDateTime(damascus, year, month, day, hour, minute);

  test('plans all three adhkar reminders for today and the next two days', () {
    final occurrences = planAdhkarReminders(now: at(2026, 12, 26, 5, 0));

    expect(occurrences, hasLength(9));
    expect(occurrences.map((o) => '${o.day} ${o.slot.key}'), <String>[
      '2026-12-26 morning',
      '2026-12-26 evening',
      '2026-12-26 sleep',
      '2026-12-27 morning',
      '2026-12-27 evening',
      '2026-12-27 sleep',
      '2026-12-28 morning',
      '2026-12-28 evening',
      '2026-12-28 sleep',
    ]);
    expect(occurrences[0].at.location, damascus);
    expect(occurrences[0].at.hour, 7);
    expect(occurrences[0].at.minute, 0);
    expect(occurrences[1].at.hour, 17);
    expect(occurrences[2].at.hour, 21);
    expect(occurrences[2].at.minute, 30);
  });

  test('a time that already passed today is not armed in the past', () {
    final occurrences = planAdhkarReminders(now: at(2026, 12, 26, 23, 0));

    expect(occurrences, hasLength(6));
    expect(occurrences.any((o) => o.day == '2026-12-26'), isFalse);
    expect(
      occurrences.every((o) => o.at.isAfter(at(2026, 12, 26, 23, 0))),
      isTrue,
    );
  });

  test('reminder ids are stable per slot and day and never collide', () {
    final first = adhkarReminderId(AdhkarReminderSlot.morning, '2026-12-26');
    final again = adhkarReminderId(AdhkarReminderSlot.morning, '2026-12-26');
    final nextDay = adhkarReminderId(AdhkarReminderSlot.morning, '2026-12-27');
    final evening = adhkarReminderId(AdhkarReminderSlot.evening, '2026-12-26');

    expect(first, again);
    expect(first, isNot(nextDay));
    expect(first, isNot(evening));
    expect(first, greaterThanOrEqualTo(0));
    expect(first, lessThanOrEqualTo(0x7FFFFFFF));
  });

  test('every notification channel uses a fresh max-importance identity', () {
    expect(kActivityChannel.id, 'khatwa_activity_v2');
    expect(kActivityChannel.importance, Importance.max);
    expect(kActivityChannel.playSound, isTrue);
    expect(kActivityChannel.enableVibration, isTrue);
    expect(AdhkarReminderService.channelId, 'adhkar_reminders_v1');
  });
}
