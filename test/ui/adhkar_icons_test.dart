import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icon_monks/icon_monks.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';

/// The Adhkar screen's icon rules, held down by a source scan (the same shape
/// `raw_clock_guard_test.dart` and `fx_single_implementation_test.dart` use).
///
/// Two rules matter enough to fail a build over: the Icon Monks package is
/// reached through **one** file, so the family can never leak screen by screen,
/// and the supplication badge is **open raised hands**, never a pointing
/// finger.
void main() {
  /// Every `.dart` file under `lib/`, with its source.
  Map<String, String> sources() {
    final out = <String, String>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      out[entity.path.replaceAll(r'\', '/')] = entity.readAsStringSync();
    }
    return out;
  }

  test('exactly one file reaches the Icon Monks package', () {
    final importers = <String>{
      for (final entry in sources().entries)
        if (entry.value.contains('package:icon_monks/')) entry.key,
    };
    expect(importers, <String>{
      'lib/ui/widgets/design/adhkar_icons.dart',
    }, reason: 'the Adhkar icon family is mapped in one place');
  });

  test('no pointing-hand glyph is ever used', () {
    final pattern = RegExp('handPointing|hand_pointing|pointingHand|fingerUp');
    final offenders = <String>[];
    for (final entry in sources().entries) {
      final lines = entry.value.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final trimmed = line.trimLeft();
        // A comment may *name* the forbidden glyphs to forbid them; only code
        // counts.
        if (trimmed.startsWith('//') || trimmed.startsWith('*')) continue;
        if (pattern.hasMatch(line)) {
          offenders.add('${entry.key}:${i + 1}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'the design forbids a pointing finger for the dua: '
          '${offenders.join(', ')}',
    );
  });

  test('the supplication badge is the open-hands glyph, not the steeple', () {
    expect(AdhkarIcons.duas, IconMonks.hands);
    expect(AdhkarIcons.duas, isNot(IconMonks.handsPraying));
  });
}
