import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/application/wird_reading.dart';

/// Today's wird, as the reader reads it: a **position** rule, held down.
///
/// Two different facts live here, and the whole point of the class is that they
/// are not the same one:
///
/// * [WirdReading.isComplete] — every page of the wird has been on screen;
/// * [WirdReading.completionDue] — the member has turned the page **past** the
///   wird, which is when the congratulation card belongs (owner, 2026-12-13).
///
/// Landing on the last page is *reading* that page. The card over it rushes the
/// member, so it is not raised until they try to go on.
void main() {
  const wird = <int>[5, 6, 7, 8];

  test('an opening in the middle of the wird counts what is behind it', () {
    final reading = WirdReading(pages: wird, openedAt: 7);
    expect(reading.seen, 3);
    expect(reading.isComplete, isFalse);
    reading.saw(8);
    expect(reading.isComplete, isTrue);
  });

  test('a jump past the wird is not reading it', () {
    final reading = WirdReading(pages: wird, openedAt: 5)
      ..saw(600)
      ..saw(601);
    expect(reading.seen, 1);
    expect(reading.isComplete, isFalse);
    // A jump is not a page turn: it says nothing about the wird being behind
    // the member, so it must not raise the card either.
    expect(reading.passedTheEnd, isFalse);
    expect(reading.completionDue, isFalse);
  });

  test('reading back and forth never counts a page twice', () {
    final reading = WirdReading(pages: wird, openedAt: 5);
    <int>[6, 7, 6, 8, 5, 7, 8].forEach(reading.saw);
    expect(reading.seen, 4);
    expect(reading.isComplete, isTrue);
  });

  test('a wird read across two openings still completes', () {
    // Closed after page 6, opened again at 7.
    final first = WirdReading(pages: wird, openedAt: 5)..saw(6);
    expect(first.isComplete, isFalse);
    final second = WirdReading(pages: wird, openedAt: 7)..saw(8);
    expect(second.isComplete, isTrue);
  });

  // ---------------------------------------------------------------------
  // The owner's rule (2026-12-13): the last page is read, not finished.
  // ---------------------------------------------------------------------
  test('landing on the last page does NOT raise the card', () {
    // A 5–8 wird, read straight through to the last page.
    final reading = WirdReading(pages: wird, openedAt: 5);
    <int>[6, 7, 8].forEach(reading.saw);
    expect(reading.isComplete, isTrue, reason: 'every page was on screen');
    expect(reading.passedTheEnd, isFalse, reason: 'page 8 is still being read');
    expect(
      reading.completionDue,
      isFalse,
      reason: 'the member is reading the last page, not finished with it',
    );
  });

  test('turning the page PAST the last page raises the card', () {
    // …and then they swipe on to page 9.
    final reading = WirdReading(pages: wird, openedAt: 5);
    <int>[6, 7, 8, 9].forEach(reading.saw);
    expect(reading.passedTheEnd, isTrue);
    expect(reading.completionDue, isTrue);
  });

  test('opening exactly on the last page is not a completion', () {
    // The seeded position must not claim what the member has not done.
    final reading = WirdReading(pages: wird, openedAt: 8);
    expect(reading.isComplete, isTrue);
    expect(reading.completionDue, isFalse);
  });

  test('opening past the whole wird is not having read it', () {
    // The saved position is account-wide and freely movable, so it is not
    // evidence of reading *this* wird: opening at 30 seeds nothing (owner's
    // report, 2026-12-15 — this used to be the bypass).
    final reading = WirdReading(pages: wird, openedAt: 30);
    expect(reading.seen, 0);
    expect(reading.isComplete, isFalse);
    expect(reading.passedTheEnd, isFalse);
    expect(reading.completionDue, isFalse);
  });

  test('a jump landing exactly past the wird does not raise the card', () {
    // The hole the audit found: `saw(lastPage + 1)` on a run that never covered
    // the wird set `passedTheEnd`, so one jump to 9 completed a 5–8 wird.
    final reading = WirdReading(pages: wird, openedAt: 5)..saw(9);
    expect(reading.isComplete, isFalse);
    expect(reading.completionDue, isFalse);
    expect(reading.jumpDetected, isTrue);
  });

  test('a jump is reported once, so the notice is not a nag', () {
    final reading = WirdReading(pages: wird, openedAt: 5)..saw(40);
    expect(reading.takeJumpNotice(), isTrue);
    expect(reading.takeJumpNotice(), isFalse);
  });

  test('reading the run in order completes, even after a later jump', () {
    final reading = WirdReading(pages: wird, openedAt: 5);
    <int>[6, 7, 8].forEach(reading.saw);
    expect(reading.isComplete, isTrue);
    reading.saw(9);
    expect(reading.completionDue, isTrue);
  });

  test('turning back after going past keeps the card due', () {
    // Once the wird is behind them it stays behind them, whichever way they
    // read next — the card is shown once, on the way past.
    final reading = WirdReading(pages: wird, openedAt: 5);
    <int>[6, 7, 8, 9, 8, 7].forEach(reading.saw);
    expect(reading.completionDue, isTrue);
  });

  test('no wird, nothing to complete', () {
    final reading = WirdReading(pages: const <int>[], openedAt: 12)..saw(12);
    expect(reading.isComplete, isFalse);
    expect(reading.completionDue, isFalse);
    expect(reading.lastPage, 0);
  });
}
