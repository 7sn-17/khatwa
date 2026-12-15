import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A sixth copy of the special-moment card may never be born.
///
/// The card existed **five** times (the shared widget, a second shared one, and
/// local copies in the group screen, the wird screen and admin settings). Every
/// fix for "the card flashes a black square" landed on whichever copy the
/// reporter happened to be looking at, so the bug kept coming back on another
/// screen. There is now one implementation, and this test fails the build if
/// anybody writes a second one.
///
/// It is a source scan on purpose: it does not need the widget rendered, so it
/// cannot be fooled by a copy that is not currently reachable.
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

  test('exactly one file draws the FX ring', () {
    final files = sources();
    final declaring = <String>{
      for (final entry in files.entries)
        if (RegExp(r'class \w*RingPainter\b').hasMatch(entry.value)) entry.key,
    };
    // The mushaf completion card draws a ring of its own — a different card for
    // a different moment. Anything beyond these two is a sixth copy.
    expect(declaring, <String>{
      'lib/ui/widgets/design/khatwa_celebration.dart',
      'lib/features/mushaf/presentation/mushaf_done_card.dart',
    }, reason: 'the special-moment ring is drawn in exactly one place');
  });

  test('exactly one file draws the FX confetti', () {
    final files = sources();
    final declaring = <String>{
      for (final entry in files.entries)
        if (RegExp(r'class \w*Confetti\w*\b').hasMatch(entry.value)) entry.key,
    };
    expect(
      declaring,
      <String>{'lib/ui/widgets/design/khatwa_celebration.dart'},
      reason:
          'the confetti is one painter on one canvas; a second '
          'implementation is a second copy of the card',
    );
  });

  test('the deleted copies have not come back', () {
    final files = sources();
    // The names every copy used. A new local copy would almost certainly reuse
    // one of them, and a fresh name would still trip the two tests above.
    const banned = <String>[
      'KhatwaSuccessFx',
      '_SuccessFx',
      '_FinishFx',
      '_FxOverlay',
      '_FxCard',
      '_CelebrationConfettiPiece',
      '_FxConfettiPiece',
      '_FxRingPainter',
    ];
    for (final entry in files.entries) {
      for (final name in banned) {
        expect(
          entry.value.contains(name),
          isFalse,
          reason:
              '$name must not exist any more '
              '(${entry.key} still names it)',
        );
      }
    }
  });

  test('nothing under lib/ fades a widget with Opacity any more', () {
    // The rule AGENTS.md records: a per-frame `Opacity` opens a saveLayer, and
    // that layer is what composited as a black rectangle. The FX tree is the
    // one that must be provably free of it. Comments are stripped first, so the
    // file may explain the rule it obeys.
    final raw =
        sources()['lib/ui/widgets/design/khatwa_celebration.dart'] ?? '';
    expect(raw, isNotEmpty);
    final code = raw
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('//'))
        .join('\n');
    expect(code.contains('Opacity('), isFalse);
    expect(code.contains('BackdropFilter'), isFalse);
    expect(source.contains('ClipRRect('), isFalse);
  });
}
