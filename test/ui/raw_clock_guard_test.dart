import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A time the member reads is **twelve-hour, everywhere** (owner, 2026-12-13).
///
/// The rule was applied to the two screens that were *reported* — the reminders
/// screen and the group log — and the member roster was never audited, so the
/// roster, the day view and the member sheet kept printing the server's `17:45`
/// (the server's `HH:mm` is right: it is the machine shape). A helper is not
/// enough to prevent the next screen from doing the same, so this walks the UI
/// sources and fails if `finishedAtLabel(` is ever called with anything but
/// `clockLabel(...)` — that is, if a surface stops going through
/// `finishedAtText` (`lib/core/time/clock_label.dart`), which converts.
void main() {
  test('no screen prints the server clock raw as a finish time', () {
    final offenders = <String>[];
    final files = Directory('lib/ui')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));

    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (!line.contains('finishedAtLabel(')) continue;
        // `finishedAtText` is the converting path; a comment is not a call.
        if (line.contains('finishedAtText(')) continue;
        if (line.trimLeft().startsWith('//')) continue;
        offenders.add('${file.path}:${i + 1}: ${line.trim()}');
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'A screen passed the server clock straight into the label; use '
          'finishedAtText(...) so it reads twelve-hour:\n'
          '${offenders.join('\n')}',
    );
  });
}
