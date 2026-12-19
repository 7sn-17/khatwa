import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/application/wird_reading.dart';

/// Today's wird, as the reader reads it.
///
/// Two facts live here:
///
/// * [WirdReading.isComplete] — every page of the wird has been read in order;
/// * [WirdReading.completionDue] — the member has gone past the portion's last
///   page, which raises the completion card («إنهاء الورد» or «مزايدة»).
///
/// Landing on the last page is *reading* that page; the card belongs to the
/// page beyond it. Skipped pages inside the portion are never credited, but
/// reaching any page beyond the portion still asks the member what they want
/// to do — the card chooses its copy from [isComplete].
void main() {
  const wird = <int>[5, 6, 7, 8];
  const start = 5; // the server's `start_pointer + 1`

  WirdReading open({int? hint}) =>
      WirdReading(pages: wird, wirdStart: start, resumeHint: hint);

  test('reading in order completes it; the card waits for the turn past', () {
    final reading = open();
    // The reader counts its opening first page.
    reading.saw(5);
    reading
      ..saw(6)
      ..saw(7)
      ..saw(8);

    expect(reading.seen, 4);
    expect(reading.isComplete, isTrue);
    expect(reading.advanced, isTrue);
    // Still no card: it is due only when they go beyond the portion.
    expect(reading.completionDue, isFalse);

    reading.saw(9);
    expect(reading.completionDue, isTrue);
    expect(reading.isComplete, isTrue);
  });

  test('a jump inside the portion reads nothing and never completes it', () {
    final reading = open()..saw(7); // jumped in

    expect(reading.seen, 0);
    expect(reading.isComplete, isFalse);
    expect(reading.completionDue, isFalse);

    reading.saw(8); // jumped to the last page, still no sequential run
    expect(reading.seen, 0);
    expect(reading.completionDue, isFalse);
  });

  test(
    'reaching a page beyond the portion raises the card even after a jump',
    () {
      final reading = open()
        ..saw(7)
        ..saw(9); // beyond the end, not read in full

      expect(reading.isComplete, isFalse);
      expect(reading.passedTheEnd, isTrue);
      expect(reading.completionDue, isTrue);
    },
  );

  test('a far page beyond the portion raises the card', () {
    final reading = open()
      ..saw(5)
      ..saw(200);

    expect(reading.isComplete, isFalse);
    expect(reading.completionDue, isTrue);
  });

  test("jumping to the last page then past it asks, not celebrates", () {
    final reading = open()
      ..saw(8)
      ..saw(9);

    expect(reading.isComplete, isFalse);
    expect(reading.completionDue, isTrue);
  });

  test('a resume continues a run on this device', () {
    // The member closed after page 6; the mark says so.
    final reading = open(hint: 6);
    expect(reading.seen, 2); // 5, 6

    reading
      ..saw(7)
      ..saw(8);
    expect(reading.isComplete, isTrue);
    expect(reading.completionDue, isFalse);

    reading.saw(9);
    expect(reading.completionDue, isTrue);
  });

  test(
    'a seeded complete run raises the card when the member goes past it',
    () {
      // The whole run is seeded and this session has not advanced it yet.
      final reading = open(hint: 8);

      expect(reading.isComplete, isTrue);
      expect(reading.advanced, isFalse);
      expect(reading.completionDue, isFalse);

      reading.saw(9);
      expect(reading.completionDue, isTrue);
    },
  );

  test("a seed below the server's own start is ignored", () {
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

  test("a new device (no hint) starts at the wird's own start", () {
    final reading = open();

    expect(reading.seen, 0);
    reading.saw(5);
    expect(reading.seen, 1);
    expect(reading.advanced, isTrue);
  });

  test('re-reading a page behind the run reads nothing new', () {
    final reading = open()
      ..saw(5)
      ..saw(6)
      ..saw(5); // back
    expect(reading.seen, 2);

    reading.saw(7);
    expect(reading.seen, 3);
  });

  test('a forward leap inside the portion is refused, not credited', () {
    final reading = open()
      ..saw(5)
      ..saw(8); // skipped 6, 7

    expect(reading.seen, 1);
    expect(reading.isComplete, isFalse);
    expect(reading.completionDue, isFalse);
  });

  test('an empty wird never completes', () {
    final reading = WirdReading(pages: const <int>[], wirdStart: 0)..saw(1);

    expect(reading.isComplete, isFalse);
    expect(reading.completionDue, isFalse);
  });

  test('a second opening past the end still asks for an answer', () {
    final first = open();
    for (final page in <int>[5, 6, 7, 8, 9]) {
      first.saw(page);
    }
    expect(first.completionDue, isTrue);

    // The reader suppresses a repeat in the same opening; a new opening that
    // goes past the end asks again.
    final second = open(hint: 8)..saw(9);
    expect(second.completionDue, isTrue);
  });
}
