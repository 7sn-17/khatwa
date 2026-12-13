import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/time/clock_label.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A time the member reads is **twelve-hour** (owner, 2026-12-13):
/// `1:05 مساءً`, never `13:05`. The stored value keeps its `HH:mm` shape,
/// so the day logic, the reminder bands and the Damascus columns are untouched.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppLocalizations ar;

  setUpAll(() async {
    ar = await AppLocalizations.delegate.load(const Locale('ar'));
  });

  test('the afternoon reads as a twelve-hour clock', () {
    expect(clockLabel('13:05', ar), '1:05 ${ar.timePm}');
    expect(clockLabel('16:40', ar), '4:40 ${ar.timePm}');
    expect(clockLabel('21:00', ar), '9:00 ${ar.timePm}');
    expect(clockLabel('23:59', ar), '11:59 ${ar.timePm}');
  });

  test('the morning too, and with its own word', () {
    expect(clockLabel('06:00', ar), '6:00 ${ar.timeAm}');
    expect(clockLabel('01:30', ar), '1:30 ${ar.timeAm}');
    expect(clockLabel('11:59', ar), '11:59 ${ar.timeAm}');
  });

  test('midnight and noon are both twelve, and differ by the word', () {
    expect(clockLabel('00:00', ar), '12:00 ${ar.timeAm}');
    expect(clockLabel('12:00', ar), '12:00 ${ar.timePm}');
  });

  test('the minutes keep their two digits', () {
    expect(clockLabel('07:04', ar), '7:04 ${ar.timeAm}');
  });

  test('something that is not a time is shown as itself, never guessed at', () {
    expect(clockLabel('', ar), isEmpty);
    expect(clockLabel('later', ar), 'later');
    expect(clockLabel('12', ar), '12');
    expect(clockLabel('24:00', ar), '24:00');
    expect(clockLabel('12:60', ar), '12:60');
  });

  // The finish-time sentence is the one the member roster prints, and it is the
  // one that kept showing `17:45` (owner's report): the label took the server's
  // clock, so the conversion has to happen inside `finishedAtText`.
  test('a finish time is the app\'s sentence, in twelve-hour form', () {
    expect(
      finishedAtText('17:45', ar),
      ar.finishedAtLabel('5:45 ${ar.timePm}'),
    );
    expect(
      finishedAtText('07:05', ar),
      ar.finishedAtLabel('7:05 ${ar.timeAm}'),
    );
    // A value that is not a clock is still shown as itself, not as 12:00.
    expect(finishedAtText('—', ar), ar.finishedAtLabel('—'));
  });
}
