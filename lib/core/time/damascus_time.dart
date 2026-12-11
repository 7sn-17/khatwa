import 'package:khatwa/core/constants/app_constants.dart';

/// The app's one time authority: the **Damascus** wall clock.
///
/// The server runs on `Asia/Damascus` and every day boundary in the product is
/// a Damascus midnight, so the device must reason in the same frame. Syria has
/// been on a fixed `UTC+3` since 2022 (DST was abolished), which lets this be
/// exact arithmetic on UTC instants instead of a lookup — no device timezone is
/// ever consulted.
///
/// The bug this exists to prevent: comparing a *device-local* midnight with a
/// Damascus wall clock. That is only accidentally right when the phone happens
/// to be in Damascus; anywhere else it lands hours off (which is how the Today
/// countdown came to end at 10:00 in the morning instead of midnight).
class DamascusTime {
  DamascusTime._();

  /// The app's timezone, kept in one place with the rest of the constants.
  static const String timeZone = AppConstants.timeZone;

  /// How far the Damascus wall clock is ahead of UTC, all year.
  static const Duration offset = Duration(hours: 3);

  /// [instant] as the Damascus wall clock, **flagged UTC**.
  ///
  /// The flag is deliberate: two values produced by [wall] can be subtracted
  /// exactly, and nothing can silently re-apply the device's own offset.
  static DateTime wall(DateTime instant) => instant.toUtc().add(offset);

  /// The Damascus midnight that closes [instant]'s own Damascus day.
  static DateTime nextMidnight(DateTime instant) {
    final now = wall(instant);
    return DateTime.utc(now.year, now.month, now.day + 1);
  }

  /// What is left of [instant]'s Damascus day — never negative.
  static Duration untilMidnight(DateTime instant) {
    final left = nextMidnight(instant).difference(wall(instant));
    return left.isNegative ? Duration.zero : left;
  }

  /// The Damascus calendar day of [instant] as `yyyy-MM-dd`, the shape the
  /// server's day columns use.
  static String dayKey(DateTime instant) {
    final now = wall(instant);
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${now.year}-$month-$day';
  }

  /// [left] as `HH:MM:SS`, for a countdown line.
  static String clock(Duration left) {
    final hours = left.inHours.toString().padLeft(2, '0');
    final minutes = (left.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (left.inSeconds % 60).toString().padLeft(2, '0');
    return '$hours:$minutes:$seconds';
  }
}
