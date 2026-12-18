import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('week labels follow the real dates, oldest first, today last', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    // Saturday 12 Dec 2026 .. Friday 18 Dec 2026.
    final dates = <DateTime>[
      for (var d = 12; d <= 18; d++) DateTime(2026, 12, d),
    ];
    expect(weekStripLabels(l10n, dates), <String>[
      'السبت',
      'الأحد',
      'الإثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'اليوم',
    ]);
  });
}
