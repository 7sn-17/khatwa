import 'package:khatwa/l10n/app_localizations.dart';

/// «أنهى ٥:٤٥ مساءً» — the one way a screen says **when** a member finished.
///
/// The server sends the finish time as `HH:mm` (its own Damascus column, which
/// must stay machine-shaped), so every surface that prints it has to convert.
/// The member roster, the day view and the member sheet each used to pass the
/// raw value into the label, which is why `17:45` survived the twelve-hour
/// change on those screens (owner's report, 2026-12-13): it was applied to
/// the two screens that were named, and this one was never audited.
///
/// The conversion therefore lives **with the label**: a caller hands over the
/// server's clock and gets the app's sentence, so there is no argument to pass
/// raw and nothing to remember. The guard test keeps it that way.
String finishedAtText(String hhmm, AppLocalizations l10n) =>
    l10n.finishedAtLabel(clockLabel(hhmm, l10n));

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
