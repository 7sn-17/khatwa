/// When the hero shows its night artwork, and how long until that changes.
///
/// The design's rule is a plain clock rule — **night is 18:00 to 05:00** —
/// because the repo has no prayer-times source and this is a cosmetic choice:
/// no network call and no new dependency is added for a picture.
///
/// The instant is still read in **Damascus** time, the app's one time
/// authority, so a member travelling sees the same hero as the app's own day
/// rather than one that flips with the phone's timezone.
///
/// Both functions are pure (they take `now`), so the boundaries are
/// unit-testable without a clock.
library;

import 'package:khatwa/core/time/damascus_time.dart';

/// Whether the hero should show its **night** artwork at [now].
bool isNightNow(DateTime now) {
  final hour = DamascusTime.wall(now).hour;
  return hour >= 18 || hour < 5;
}

/// How long is left until the hero's artwork next changes, at [now].
///
/// The boundaries are 05:00 and 18:00 Damascus, so the returned duration never
/// exceeds twelve hours and is never negative.
Duration untilHeroPeriodChange(DateTime now) {
  final damascus = DamascusTime.wall(now);
  final hour = damascus.hour;
  final DateTime boundary;
  if (hour < 5) {
    boundary = DateTime.utc(damascus.year, damascus.month, damascus.day, 5);
  } else if (hour < 18) {
    boundary = DateTime.utc(damascus.year, damascus.month, damascus.day, 18);
  } else {
    boundary = DateTime.utc(damascus.year, damascus.month, damascus.day + 1, 5);
  }
  final left = boundary.difference(damascus);
  return left.isNegative ? Duration.zero : left;
}
