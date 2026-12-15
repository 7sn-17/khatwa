import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/time/countdown_label.dart';
import 'package:khatwa/l10n/app_localizations.dart';

/// The countdown's buckets and its source of truth.
///
/// The wording is the owner's three shapes (days, hours, «less than an hour»),
/// and the clock it is measured against is the **server's** — a device that is
/// wrong must not move a window.
void main() {
  final l10n = lookupAppLocalizations(const Locale('ar'));
  final now = DateTime.utc(2026, 12, 15, 10);

  test('a finished window says «انتهت»', () {
    expect(sanctionCountdown(now, now, l10n), l10n.sanctionEnded);
    expect(
      sanctionCountdown(now.subtract(const Duration(hours: 2)), now, l10n),
      l10n.sanctionEnded,
    );
  });

  test('under an hour is the owner wording', () {
    expect(
      sanctionCountdown(now.add(const Duration(minutes: 1)), now, l10n),
      l10n.sanctionLessThanHour,
    );
    expect(
      sanctionCountdown(now.add(const Duration(minutes: 59)), now, l10n),
      l10n.sanctionLessThanHour,
    );
  });

  test('hours are counted, and never rounded up into days', () {
    expect(
      sanctionCountdown(now.add(const Duration(hours: 5)), now, l10n),
      l10n.sanctionCountdownHours(5),
    );
    expect(
      sanctionCountdown(now.add(const Duration(hours: 23)), now, l10n),
      l10n.sanctionCountdownHours(23),
    );
  });

  test('days are counted from the whole days left', () {
    expect(
      sanctionCountdown(now.add(const Duration(days: 1)), now, l10n),
      l10n.sanctionCountdownDays(1),
    );
    expect(
      sanctionCountdown(now.add(const Duration(days: 3)), now, l10n),
      l10n.sanctionCountdownDays(3),
    );
    // 6 days and 23 hours is still «6 أيام», not a seventh day.
    expect(
      sanctionCountdown(now.add(const Duration(days: 6, hours: 23)), now, l10n),
      l10n.sanctionCountdownDays(6),
    );
    expect(
      sanctionCountdown(now.add(const Duration(days: 30)), now, l10n),
      l10n.sanctionCountdownDays(30),
    );
  });

  test("the wording is the owner's, in the app's own Arabic", () {
    expect(l10n.sanctionCountdownDays(1), contains('يوم'));
    expect(l10n.sanctionCountdownDays(2), contains('يومان'));
    expect(l10n.sanctionCountdownDays(3), contains('أيام'));
    expect(l10n.sanctionCountdownHours(5), contains('ساعات'));
    expect(l10n.sanctionCountdownHours(1), contains('ساعة'));
    expect(l10n.sanctionEnded, 'انتهت');
    expect(l10n.sanctionLessThanHour, 'بقي أقل من ساعة');
  });

  test('the server clock decides, not the device', () {
    // The same window read with a device clock an hour *ahead* of the server:
    // the server's answer is a whole day, the device's would be hours — so the
    // server's is the one that must be shown.
    final endsAt = DateTime.utc(2026, 12, 16, 10);
    final serverNow = DateTime.utc(2026, 12, 15, 10);
    final deviceNow = DateTime.utc(2026, 12, 15, 11);
    expect(
      sanctionCountdown(endsAt, serverNow, l10n),
      l10n.sanctionCountdownDays(1),
    );
    // With the wrong clock the answer would have been different.
    expect(
      sanctionCountdown(endsAt, serverNow, l10n),
      isNot(sanctionCountdown(endsAt, deviceNow, l10n)),
    );
  });

  test('the presets the dialog offers are the ones the server knows', () {
    // A mute of 7 days ends about a week out, and 24h about a day.
    expect(
      sanctionCountdown(now.add(const Duration(days: 7)), now, l10n),
      l10n.sanctionCountdownDays(7),
    );
    expect(
      sanctionCountdown(now.add(const Duration(hours: 24)), now, l10n),
      l10n.sanctionCountdownDays(1),
    );
  });
}
