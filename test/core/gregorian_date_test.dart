import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/time/gregorian_date.dart';

void main() {
  test('all Gregorian month names are the standard Arabic names', () {
    expect(GregorianDate.monthNames, <String>[
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ]);
    for (final levantine in <String>[
      'كانون',
      'شباط',
      'آذار',
      'نيسان',
      'أيار',
      'حزيران',
      'تموز',
      'أيلول',
      'تشرين',
    ]) {
      expect(GregorianDate.monthNames.join(), isNot(contains(levantine)));
    }
  });

  test('month/year and compact date range include the year', () {
    expect(GregorianDate.monthYear(DateTime(2026, 12, 31)), 'ديسمبر 2026');
    expect(
      GregorianDate.dateRange(DateTime(2026, 4, 24), DateTime(2026, 4, 30)),
      '24 – 30 أبريل 2026',
    );
    expect(
      GregorianDate.dateRange(DateTime(2026, 12, 26), DateTime(2027, 1, 1)),
      '26 ديسمبر 2026 – 1 يناير 2027',
    );
    expect(
      GregorianDate.dateRange(DateTime(2027, 1, 30), DateTime(2027, 2, 5)),
      '30 يناير – 5 فبراير 2027',
    );
  });
}
