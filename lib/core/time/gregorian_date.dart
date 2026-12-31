/// Gregorian month/date labels in the app's standard Arabic month names.
///
/// The app uses the internationally familiar Gregorian names (يناير، فبراير،
/// مارس …), never Levantine names. Keeping the list in one place means every
/// surface that names a month agrees.
class GregorianDate {
  GregorianDate._();

  /// January through December in Arabic.
  static const List<String> monthNames = <String>[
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
  ];

  /// The Arabic name of [month] (1–12).
  static String monthName(int month) => monthNames[month - 1];

  /// `ديسمبر 2026`.
  static String monthYear(DateTime day) =>
      '${monthName(day.month)} ${day.year}';

  /// `26 ديسمبر 2026`.
  static String fullDate(DateTime day) =>
      '${day.day} ${monthName(day.month)} ${day.year}';

  /// A compact week range containing both dates and the year.
  ///
  /// Same month: `24 – 30 أبريل 2027`; same year:
  /// `26 ديسمبر – 1 يناير 2027`; across years both years are written.
  static String dateRange(DateTime start, DateTime end) {
    if (start.year == end.year && start.month == end.month) {
      return '${start.day} – ${end.day} ${monthName(end.month)} ${end.year}';
    }
    if (start.year == end.year) {
      return '${start.day} ${monthName(start.month)} – '
          '${end.day} ${monthName(end.month)} ${end.year}';
    }
    return '${fullDate(start)} – ${fullDate(end)}';
  }

  /// Parses a server `yyyy-MM-dd` day string into a local date-only value.
  static DateTime? parseDay(Object? raw) {
    if (raw is! String || raw.length < 10) return null;
    return DateTime.tryParse(raw.substring(0, 10));
  }
}
