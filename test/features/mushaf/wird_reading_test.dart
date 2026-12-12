import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/application/wird_reading.dart';

/// Today's wird, as the reader reads it: a **position** rule, held down.
///
/// The completion card may only be raised when the member has really been
/// through the wird — not when they arrived somewhere, and not twice for the
/// same page.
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
    final reading = WirdReading(pages: wird, openedAt: 5);
    reading.saw(600);
    reading.saw(601);
    expect(reading.seen, 1);
    expect(reading.isComplete, isFalse);
  });

  test('reading back and forth never counts a page twice', () {
    final reading = WirdReading(pages: wird, openedAt: 5);
    for (final page in <int>[6, 7, 6, 8, 5, 7, 8]) {
      reading.saw(page);
    }
    expect(reading.seen, 4);
    expect(reading.isComplete, isTrue);
  });

  test('a wird read across two openings still completes', () {
    // Closed after page 6, opened again at 7.
    final first = WirdReading(pages: wird, openedAt: 5)..saw(6);
    expect(first.isComplete, isFalse);
    final second = WirdReading(pages: wird, openedAt: 7);
    second.saw(8);
    expect(second.isComplete, isTrue);
  });

  test('opening past the whole wird counts as read through', () {
    final reading = WirdReading(pages: wird, openedAt: 30);
    expect(reading.isComplete, isTrue);
  });

  test('no wird, nothing to complete', () {
    final reading = WirdReading(pages: const <int>[], openedAt: 12);
    reading.saw(12);
    expect(reading.isComplete, isFalse);
  });
}
