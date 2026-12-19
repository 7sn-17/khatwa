import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The gentle in-app nudge that offers the home-screen prayer widgets while
/// the member is looking at the prayer countdown.
///
/// It is deliberately quiet: never in front of a widget that already exists,
/// at most once every [minInterval], and never more than [maxShows] times in
/// total. Both the last time and the number of times shown are stored on the
/// device.
abstract final class PrayerWidgetReminder {
  const PrayerWidgetReminder._();

  static const Duration minInterval = Duration(days: 3);
  static const int maxShows = 3;
  static const String lastShownKey =
      'khatwa.prayer.widget.reminder.last_shown.v1';
  static const String shownCountKey =
      'khatwa.prayer.widget.reminder.shown_count.v1';

  /// Pure eligibility rule, used by the screen and covered by tests.
  static bool shouldShow({
    required DateTime now,
    int? lastShownMs,
    int shownCount = 0,
    bool hasPlacedWidget = false,
  }) {
    if (hasPlacedWidget) return false;
    if (shownCount >= maxShows) return false;
    if (lastShownMs == null) return true;
    final elapsed = now.millisecondsSinceEpoch - lastShownMs;
    if (elapsed < 0) return false;
    return elapsed >= minInterval.inMilliseconds;
  }

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } on Object {
      return null;
    }
  }

  /// Checks eligibility including whether a Khatwa widget is already placed.
  static Future<bool> shouldShowNow({DateTime? now}) async {
    final prefs = await _prefs();
    final instances = await PrayerDevice.widgetInstances();
    return shouldShow(
      now: now ?? DateTime.now(),
      lastShownMs: prefs?.getInt(lastShownKey),
      shownCount: prefs?.getInt(shownCountKey) ?? 0,
      hasPlacedWidget: instances.isNotEmpty,
    );
  }

  /// Records that the reminder was actually shown (one more time, now).
  static Future<void> recordShown({DateTime? now}) async {
    final prefs = await _prefs();
    if (prefs == null) return;
    final at = now ?? DateTime.now();
    final count = (prefs.getInt(shownCountKey) ?? 0) + 1;
    await prefs.setInt(lastShownKey, at.millisecondsSinceEpoch);
    await prefs.setInt(shownCountKey, count);
  }

  /// Dismissing («لاحقاً») is respected: it moves the last-shown instant
  /// forward just like a real showing, so the reminder cannot return
  /// immediately when the screen is reopened.
  static Future<void> dismiss({DateTime? now}) async {
    final prefs = await _prefs();
    if (prefs == null) return;
    final at = now ?? DateTime.now();
    await prefs.setInt(lastShownKey, at.millisecondsSinceEpoch);
    await prefs.setInt(shownCountKey, prefs.getInt(shownCountKey) ?? 0);
  }

  /// Test helper: forget the reminder's stored device state.
  static Future<void> reset() async {
    final prefs = await _prefs();
    if (prefs == null) return;
    await prefs.remove(lastShownKey);
    await prefs.remove(shownCountKey);
  }
}
