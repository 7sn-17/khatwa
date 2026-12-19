import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reminder rules: quiet, bounded, never with a placed widget', () {
    final now = DateTime(2026, 12, 20, 12);
    expect(PrayerWidgetReminder.shouldShow(now: now), isTrue);
    expect(
      PrayerWidgetReminder.shouldShow(now: now, hasPlacedWidget: true),
      isFalse,
    );
    expect(PrayerWidgetReminder.shouldShow(now: now, shownCount: 3), isFalse);
    expect(
      PrayerWidgetReminder.shouldShow(
        now: now,
        lastShownMs: now
            .subtract(const Duration(days: 2))
            .millisecondsSinceEpoch,
      ),
      isFalse,
    );
    expect(
      PrayerWidgetReminder.shouldShow(
        now: now,
        lastShownMs: now
            .subtract(const Duration(days: 3))
            .millisecondsSinceEpoch,
      ),
      isTrue,
    );
    expect(
      PrayerWidgetReminder.shouldShow(
        now: now,
        lastShownMs: now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      ),
      isFalse,
    );
  });

  test(
    'show/dismiss persist the instant and count; placed widget hides it',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const channel = MethodChannel('khatwa/prayer_device');
      var instances = <Object?>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'widgetInstances') return instances;
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final now = DateTime(2026, 12, 20, 12);
      expect(await PrayerWidgetReminder.shouldShowNow(now: now), isTrue);
      await PrayerWidgetReminder.recordShown(now: now);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(PrayerWidgetReminder.shownCountKey), 1);
      expect(
        prefs.getInt(PrayerWidgetReminder.lastShownKey),
        now.millisecondsSinceEpoch,
      );
      expect(await PrayerWidgetReminder.shouldShowNow(now: now), isFalse);
      expect(
        await PrayerWidgetReminder.shouldShowNow(
          now: now.add(const Duration(days: 3)),
        ),
        isTrue,
      );

      // Dismissing pushes the cooldown forward and is respected immediately.
      final later = now.add(const Duration(days: 3));
      await PrayerWidgetReminder.dismiss(now: later);
      expect(
        await PrayerWidgetReminder.shouldShowNow(
          now: later.add(const Duration(hours: 1)),
        ),
        isFalse,
      );

      // A placed widget suppresses the reminder regardless of elapsed time.
      instances = <Object?>[
        <String, Object?>{'id': 7, 'family': 'timeDate', 'config': ''},
      ];
      expect(
        await PrayerWidgetReminder.shouldShowNow(
          now: later.add(const Duration(days: 10)),
        ),
        isFalse,
      );
      await PrayerWidgetReminder.reset();
      expect(
        (await SharedPreferences.getInstance()).getInt(
          PrayerWidgetReminder.shownCountKey,
        ),
        isNull,
      );
    },
  );
}
