import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/adhkar/application/adhkar_clock.dart';
import 'package:khatwa/features/adhkar/application/adhkar_windows.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final base = fixedAdhkarWindowClock(DateTime(2026, 12, 31));
  final timesFor = base.timesFor;

  AdhkarWindow? active(String key, DateTime at) =>
      activeAdhkarWindowForProgressKey(
        progressKey: key,
        at: at,
        timesFor: timesFor,
      );

  test('sleep 23:50 and 00:10 are one window; after Fajr starts fresh', () {
    final lateNight = active('sleep', DateTime(2026, 12, 31, 23, 50));
    final afterMidnight = active('sleep', DateTime(2027, 1, 1, 0, 10));
    expect(lateNight, isNotNull);
    expect(afterMidnight, isNotNull);
    expect(lateNight!.windowKey, 'sleep:2026-12-31');
    expect(afterMidnight!.windowKey, 'sleep:2026-12-31');
    expect(afterMidnight.anchorDay, DateTime(2026, 12, 31));
    expect(lateNight.contains(DateTime(2027, 1, 1, 0, 10)), isTrue);

    expect(active('sleep', DateTime(2027, 1, 1, 5, 29)), isNotNull);
    expect(active('sleep', DateTime(2027, 1, 1, 5, 30)), isNull);
    expect(active('sleep', DateTime(2027, 1, 1, 12, 0)), isNull);
    final nextNight = active('sleep', DateTime(2027, 1, 1, 19, 16));
    expect(nextNight!.windowKey, 'sleep:2027-01-01');
    expect(nextNight.anchorDay, DateTime(2027, 1, 1));
  });

  test('waking ends at 09:00, morning at 18:00, evening crosses midnight', () {
    expect(
      active('waking', DateTime(2026, 12, 31, 5, 30))?.windowKey,
      'waking:2026-12-31',
    );
    expect(
      active('waking', DateTime(2026, 12, 31, 8, 59))?.windowKey,
      'waking:2026-12-31',
    );
    expect(active('waking', DateTime(2026, 12, 31, 9, 0)), isNull);

    expect(
      active('morning', DateTime(2026, 12, 31, 9, 0))?.windowKey,
      'morning:2026-12-31',
    );
    expect(
      active('morning', DateTime(2026, 12, 31, 17, 59))?.windowKey,
      'morning:2026-12-31',
    );
    expect(active('morning', DateTime(2026, 12, 31, 18, 0)), isNull);

    expect(active('evening', DateTime(2026, 12, 31, 17, 59)), isNull);
    expect(
      active('evening', DateTime(2026, 12, 31, 18, 0))?.windowKey,
      'evening:2026-12-31',
    );
    expect(
      active('evening', DateTime(2027, 1, 1, 0, 10))?.windowKey,
      'evening:2026-12-31',
    );
    expect(active('evening', DateTime(2027, 1, 1, 5, 30)), isNull);
  });

  test('after-prayer is prayer to next prayer and five independent sets', () {
    final day = DateTime(2026, 12, 31);
    final dhuhr = DateTime(2026, 12, 31, 12, 15);
    final asr = DateTime(2026, 12, 31, 15, 20);
    final maghrib = DateTime(2026, 12, 31, 17, 45);
    final isha = DateTime(2026, 12, 31, 19, 15);

    expect(
      active('after_prayer:dhuhr', dhuhr.subtract(const Duration(minutes: 1))),
      isNull,
    );
    expect(
      active('after_prayer:dhuhr', dhuhr)?.windowKey,
      'after_prayer:dhuhr:2026-12-31',
    );
    expect(
      active(
        'after_prayer:dhuhr',
        asr.subtract(const Duration(minutes: 1)),
      )?.progressKey,
      'after_prayer:dhuhr',
    );
    expect(active('after_prayer:dhuhr', asr), isNull);
    expect(
      active('after_prayer:asr', asr)?.windowKey,
      'after_prayer:asr:2026-12-31',
    );

    // Maghrib and Isha are separate even minutes apart in winter.
    expect(
      active('after_prayer:maghrib', maghrib)?.progressKey,
      'after_prayer:maghrib',
    );
    expect(
      active(
        'after_prayer:maghrib',
        isha.subtract(const Duration(minutes: 1)),
      )?.progressKey,
      'after_prayer:maghrib',
    );
    expect(active('after_prayer:maghrib', isha), isNull);
    expect(active('after_prayer:isha', isha)?.progressKey, 'after_prayer:isha');

    // Isha crosses midnight and ends at Fajr on the next day.
    final afterMidnight = DateTime(2027, 1, 1, 0, 10);
    expect(
      active('after_prayer:isha', afterMidnight)?.windowKey,
      'after_prayer:isha:2026-12-31',
    );
    expect(active('after_prayer:isha', DateTime(2027, 1, 1, 5, 30)), isNull);
    expect(
      active('after_prayer:fajr', DateTime(2027, 1, 1, 5, 30))?.windowKey,
      'after_prayer:fajr:2027-01-01',
    );
    expect(day, DateTime(2026, 12, 31));
  });

  test('local progress anchored to the window survives midnight', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final sleep = active('sleep', DateTime(2026, 12, 31, 23, 50))!;
    // Progress stored under the window anchor from 23:50.
    await prefs.setString(
      'khatwa.adhkar.progress.v1.2026-12-31',
      '{"sleep":{"counts":{"a":1},"completed":1,"total":1}}',
    );
    final afterMidnight = active('sleep', DateTime(2027, 1, 1, 0, 10))!;
    expect(afterMidnight.anchorDay, sleep.anchorDay);
    final raw = prefs.getString(
      'khatwa.adhkar.progress.v1.${afterMidnight.anchorDay.year}-'
      '${afterMidnight.anchorDay.month.toString().padLeft(2, '0')}-'
      '${afterMidnight.anchorDay.day.toString().padLeft(2, '0')}',
    );
    expect(raw, isNotNull);
    expect(raw!, contains('"completed":1'));
  });
}
