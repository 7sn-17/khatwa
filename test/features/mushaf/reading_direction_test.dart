import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  test('the default is the natural Arabic page turn', () {
    expect(ReadingDirection.fallback, ReadingDirection.right);
    expect(ReadingDirection.fromStorage(null), ReadingDirection.right);
    expect(ReadingDirection.fromStorage('nonsense'), ReadingDirection.right);
  });

  test('every option round-trips through its stored value', () {
    for (final direction in ReadingDirection.values) {
      expect(ReadingDirection.fromStorage(direction.storageKey), direction);
      expect(direction.storageKey, isNotEmpty);
    }
    // The three specified options, and only those.
    expect(ReadingDirection.values, hasLength(3));
    expect(ReadingDirection.values.map((d) => d.storageKey), <String>[
      'down',
      'right',
      'left',
    ]);
  });

  test('the axes and the reversed pager match the option', () {
    expect(ReadingDirection.down.isVertical, isTrue);
    expect(ReadingDirection.right.isVertical, isFalse);
    // Swipe *right* to advance: the horizontal pager runs reversed.
    expect(ReadingDirection.right.reversed, isTrue);
    expect(ReadingDirection.left.reversed, isFalse);
  });

  test('each option carries its own icon', () {
    expect(ReadingDirection.down.icon, LucideIcons.arrowDown);
    expect(ReadingDirection.right.icon, LucideIcons.arrowRight);
    expect(ReadingDirection.left.icon, LucideIcons.arrowLeft);
  });
}
