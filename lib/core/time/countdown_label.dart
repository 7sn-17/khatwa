import 'package:khatwa/l10n/app_localizations.dart';

/// How long a sanction still has to run, in the app's own words.
///
/// Measured from the **server's** clock — every read that shows a sanction
/// carries `serverNow`, and that is what goes in here. A phone whose date is
/// wrong must never make a live sanction read as finished, or a finished one
/// read as live, so the device clock is never consulted. Both instants are
/// absolute (UTC), so the difference is timezone-free; the wording needs no
/// Damascus conversion because a remaining *duration* is not a clock.
///
/// The buckets are the owner's: days, then hours, then «less than an hour»,
/// and «finished» at zero.
String sanctionCountdown(
  DateTime endsAt,
  DateTime serverNow,
  AppLocalizations l10n,
) {
  final left = endsAt.difference(serverNow);
  if (left <= Duration.zero) return l10n.sanctionEnded;
  if (left.inHours < 1) return l10n.sanctionLessThanHour;
  if (left.inDays < 1) return l10n.sanctionCountdownHours(left.inHours);
  return l10n.sanctionCountdownDays(left.inDays);
}
