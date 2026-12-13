import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The update UI is **one** row again (owner, 2026-12-13).
///
/// A «التحديثات السريعة» status row was tried and rejected: it read like a
/// technical dashboard and cluttered Settings. The member has one
/// «تحديثات التطبيق» row, which checks both channels silently; a patch is felt
/// as the top progress strip and then «ما الجديد» after the restart. This test
/// is here so the row is not quietly re-introduced.
void main() {
  test('no OTA status surface exists in the UI or the strings', () {
    final offenders = <String>[];

    for (final entry in <String, String>{
      'lib/ui': 'otaStatus',
      'lib/l10n': 'otaStatus',
    }.entries) {
      final marker = entry.value;
      for (final file
          in Directory(entry.key)
              .listSync(recursive: true)
              .whereType<File>()
              .where(
                (f) => f.path.endsWith('.dart') || f.path.endsWith('.arb'),
              )) {
        if (file.readAsStringSync().contains(marker)) {
          offenders.add(file.path);
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'The OTA status row was removed on purpose; the single update row is '
          'the whole surface:\n${offenders.join('\n')}',
    );
  });
}
