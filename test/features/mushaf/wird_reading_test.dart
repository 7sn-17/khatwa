import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/application/wird_reading.dart';

/// Today's wird, as the reader reads it — a **sequential read**, held down.
///
/// Two different facts live here, and the whole point of the class is that they
/// are not the same one:
///
/// * [WirdReading.isComplete] — every page of the wird has been covered;
/// * [WirdReading.completionDue] — the member has turned the page **past** the
///   wird *and this session advanced it*, which is when the card belongs.
///
/// Landing on the last page is *reading* that page. The card over it rushes the
/// member, so it is not raised until they try to go on.
void main() {
  const wird = <int>[5, 6, 7, 8];
  const start = 5; // the server's `start_pointer + 1`

  WirdReading open({int? hint}) =>
      WirdReading(pages: wird, wirdStart: start, resumeHint: hint);

  test('a jump into the wird seeds nothing and never counts', () {
    // Owner's report: a surah/juz jump used to seed the run from the account
    // position, so the card appeared for pages nobody read.
    final reading = open();

    reading.saw(7); // jumped in
    expect(reading.seen, 0);
    expect(reading.jumpDetected, isTrue);
    expect(reading.isComplete, isFalse);

    reading.saw(8);
    reading.saw(9); // past the end
    expect(reading.completionDue, isFalse);
  });

  test('a jump to the wird\'s last page does not complete it', () {
    final reading = open();

    reading.saw(8);
    reading.saw(9);

    expect(reading.isComplete, isFalse);
    expect(reading.completionDue, isFalse);
  });

  test('reading the run in order completes it', () {
    final reading = open();

    for (final page in wird) {
      reading.saw(page);
    }

    expect(reading.seen, 4);
    expect(reading.isComplete, isTrue);
    // Still no card: it is due only when they turn past the end.
    expect(reading.completionDue, isFalse);

    reading.saw(9);
    expect(reading.completionDue, isTrue);
  });

  test('a resume continues a run on this device', () {
    // The member closed after page 6; the mark says so.
    final reading = open(hint: 6);
    expect(reading.seen, 2); // 5, 6

    reading.saw(7);
    reading.saw(8);
    reading.saw(9);

    expect(reading.isComplete, isTrue);
    expect(reading.completionDue, isTrue);
  });

  test('a seeded run may not complete by turning past the end', () {
    // The whole run is seeded, and nothing was read in this session.
    final reading = open(hint: 8);

    expect(reading.isComplete, isTrue);
    expect(reading.advanced, isFalse);

    reading.saw(9); // past the end, nothing read
    expect(reading.completionDue, isFalse);
    // …and the member is told it was a skip, not congratulated.
    expect(reading.jumpDetected, isTrue);
  });

  test('a seed below the server\'s own start is ignored', () {
    // A mark from before the server recorded this wird's origin: not evidence.
    final reading = open(hint: 4);

    expect(reading.seen, 0);
    reading.saw(5);
    expect(reading.seen, 1);
  });

  test('a seed outside the wird is ignored', () {
    expect(open(hint: 60).seen, 0);
    expect(open(hint: 2).seen, 0);
  });

  test('a new device (no hint) starts at the wird\'s own start', () {
    final reading = open();

    expect(reading.seen, 0);
    reading.saw(5);
    expect(reading.seen, 1);
    expect(reading.advanced, isTrue);
  });

  test('re-reading a page behind the run reads nothing new', () {
    final reading = open();

    reading.saw(5);
    reading.saw(6);
    reading.saw(5); // back
    expect(reading.seen, 2);
    expect(reading.jumpDetected, isFalse);

    reading.saw(7);
    expect(reading.seen, 3);
  });

  test('a forward leap is refused, not credited', () {
    final reading = open();

    reading.saw(5);
    reading.saw(8); // skipped 6, 7
    expect(reading.seen, 1);
    expect(reading.jumpDetected, isTrue);
  });

  test('an empty wird never completes', () {
    final reading = WirdReading(pages: const <int>[], wirdStart: 0);

    reading.saw(1);
    expect(reading.isComplete, isFalse);
    expect(reading.completionDue, isFalse);
  });

  test('a second opening after the card does not raise it again', () {
    // The reader keeps `_wirdPrompted` for the session; the class itself must
    // never claim a card for a run that was only seeded.
    final first = open();
    for (final page in wird) {
      first.saw(page);
    }
    first.saw(9);
    expect(first.completionDue, isTrue);

    // A new opening on the same device, seeded from the mark: complete, but
    // nothing read yet — and no card.
    final second = open(hint: 8);
    second.saw(9);
    expect(second.completionDue, isFalse);
  });
}
