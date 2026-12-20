/// Content helpers for the Adhkar landing's daily-remembrance capsule.
library;

/// One remembrance shown in the landing hero's capsule and detail sheet.
class AdhkarDailyDhikr {
  /// Creates a remembrance.
  const AdhkarDailyDhikr({
    required this.id,
    required this.text,
    this.source,
    this.repeat,
  });

  /// A stable id, so the pick can be tested and logged.
  final String id;

  /// The full Arabic text. Shown whole in the detail sheet, excerpted in the
  /// capsule — never truncated in the middle of a word.
  final String text;

  /// Where it comes from, when a verified reference exists. `null` = unknown,
  /// and nothing is then drawn.
  final String? source;

  /// How many times it is said, when the corpus says so.
  final String? repeat;
}

/// An excerpt of [text] that fits the hero capsule: cut at a word boundary,
/// with an ellipsis, so a long remembrance never breaks the layout.
String dhikrExcerpt(String text, {int maxChars = 52}) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= maxChars) return clean;
  final cut = clean.substring(0, maxChars);
  final lastSpace = cut.lastIndexOf(' ');
  final head = lastSpace > maxChars ~/ 2 ? cut.substring(0, lastSpace) : cut;
  return '${head.trimRight()}…';
}
