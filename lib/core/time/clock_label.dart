import 'package:khatwa/l10n/app_localizations.dart';

/// The app's **one** wall-clock label: `HH:mm` in, a 12-hour time out.
///
/// The owner's rule (2026-12-13): a time the member *reads* is a twelve-hour
/// clock with a morning/evening word — `1:05 مساءً`, never `13:05`. The
/// `HH:mm` shape is unchanged everywhere it is **stored, sent or compared**
/// (the reminder values, the server's Damascus columns, the day logic), so this
/// is a display rule and nothing else.
///
/// The implementation sits in one function on purpose: the group log had its
/// own copy, and the reminder screen showed the raw stored value. One helper
/// means a time can never read two ways on two screens.
///
/// Input that is not a time is returned untouched rather than guessed at, so a
/// malformed server value is visible as itself instead of becoming `12:00`.
String clockLabel(String hhmm, AppLocalizations l10n) {
  final parts = hhmm.split(':');
  if (parts.length != 2) return hhmm;
  final hour24 = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour24 == null || minute == null) return hhmm;
  if (hour24 < 0 || hour24 > 23 || minute < 0 || minute > 59) return hhmm;

  // 0 → 12 (midnight), 12 → 12 (noon), 13 → 1, …: the hour modulo twelve, with
  // the twelfth hour named twelve because a clock has no zero.
  final hour = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final mm = minute.toString().padLeft(2, '0');
  final suffix = hour24 < 12 ? l10n.timeAm : l10n.timePm;
  return '$hour:$mm $suffix';
}
