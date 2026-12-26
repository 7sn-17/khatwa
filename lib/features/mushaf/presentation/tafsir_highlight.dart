import 'package:flutter/foundation.dart';

/// What a highlighted tafsir phrase emphasises.
enum TafsirHighlightKind {
  /// An act of faith or worship (emerald).
  emerald,

  /// Divine mercy, reward or consequence (gold).
  gold,
}

/// One contiguous piece of a tafsir paragraph.
@immutable
class TafsirHighlightSpan {
  /// Creates a span.
  const TafsirHighlightSpan(this.text, this.kind);

  /// The original text, diacritics preserved.
  final String text;

  /// The emphasis, or null for ordinary text.
  final TafsirHighlightKind? kind;
}

/// Key phrases highlighted emerald in the reader's tafsir typography.
const List<String> kTafsirEmeraldPhrases = <String>[
  'آمنوا بالله ورسوله',
  'صدّقوا بالله ورسوله',
  'صَدَّقوا بالله ورسوله',
  'عملوا بشرعه',
  'تركوا ديارهم',
  'تركوا أوطانهم',
  'مهاجرين إلى الله',
  'جاهدوا في سبيل الله',
  'في سبيل الله',
  'أقاموا الصلاة',
  'آتوا الزكاة',
  'آمنوا وعملوا الصالحات',
  'عملوا الصالحات',
  'الإيمان',
  'التقوى',
  'التوحيد',
  'طاعة الله',
  'ذكر الله',
  'الخشوع',
  'الصبر',
  'الشكر',
  'الأعمال الصالحة',
  'الصلوات',
  'الصلاة',
];

/// Key phrases highlighted gold in the reader's tafsir typography.
const List<String> kTafsirGoldPhrases = <String>[
  'يطمعون في فضل الله وثوابه',
  'فضل الله وثوابه',
  'يرجون رحمة الله',
  'رحمة الله',
  'غفور رحيم',
  'غفور لذنوب',
  'رحيم بهم',
  'رحمته',
  'مغفرته',
  'المغفرة',
  'الجنة',
  'الجنات',
  'النعيم',
  'الثواب',
  'الأجر',
  'العذاب',
  'النار',
  'جهنم',
  'الهداية',
  'الرزق',
];

/// Splits [text] into ordinary and highlighted spans.
///
/// Matching ignores diacritics and hamza/alef forms so the same phrase is found
/// in every vocalised edition, while the returned text is always the original
/// substring with its diacritics untouched.
List<TafsirHighlightSpan> highlightTafsir(String text) {
  if (text.isEmpty) return const <TafsirHighlightSpan>[];
  final normalized = StringBuffer();
  final origins = <int>[];
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    final mapped = _mapChar(char);
    if (mapped == null) continue;
    if (mapped == ' ' &&
        normalized.isNotEmpty &&
        normalized.toString().endsWith(' ')) {
      continue;
    }
    normalized.write(mapped);
    origins.add(i);
  }
  final haystack = normalized.toString();
  if (haystack.isEmpty) {
    return <TafsirHighlightSpan>[TafsirHighlightSpan(text, null)];
  }

  final matches = <_HighlightMatch>[];
  void collect(List<String> phrases, TafsirHighlightKind kind) {
    for (final phrase in phrases) {
      final needle = _normalize(phrase);
      if (needle.isEmpty) continue;
      var from = 0;
      while (true) {
        final at = haystack.indexOf(needle, from);
        if (at < 0) break;
        matches.add(_HighlightMatch(at, at + needle.length, kind));
        from = at + 1;
      }
    }
  }

  collect(kTafsirEmeraldPhrases, TafsirHighlightKind.emerald);
  collect(kTafsirGoldPhrases, TafsirHighlightKind.gold);
  if (matches.isEmpty) {
    return <TafsirHighlightSpan>[TafsirHighlightSpan(text, null)];
  }
  matches.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    if (byStart != 0) return byStart;
    return (b.end - b.start).compareTo(a.end - a.start);
  });

  final spans = <TafsirHighlightSpan>[];
  var cursor = 0;
  for (final match in matches) {
    if (match.start < cursor) continue;
    final start = origins[match.start];
    final end = match.end < origins.length ? origins[match.end] : text.length;
    if (start < cursor) continue;
    if (start > cursor) {
      spans.add(TafsirHighlightSpan(text.substring(cursor, start), null));
    }
    spans.add(TafsirHighlightSpan(text.substring(start, end), match.kind));
    cursor = end;
  }
  if (cursor < text.length) {
    spans.add(TafsirHighlightSpan(text.substring(cursor), null));
  }
  return spans;
}

class _HighlightMatch {
  const _HighlightMatch(this.start, this.end, this.kind);
  final int start;
  final int end;
  final TafsirHighlightKind kind;
}

String _normalize(String input) {
  final buffer = StringBuffer();
  for (var i = 0; i < input.length; i++) {
    final mapped = _mapChar(input[i]);
    if (mapped == null) continue;
    if (mapped == ' ' && buffer.isNotEmpty && buffer.toString().endsWith(' ')) {
      continue;
    }
    buffer.write(mapped);
  }
  return buffer.toString().trim();
}

String? _mapChar(String char) {
  final code = char.codeUnitAt(0);
  // Tashkeel, Quranic annotation marks and tatweel are not part of a match.
  if ((code >= 0x064B && code <= 0x065F) ||
      code == 0x0670 ||
      (code >= 0x06D6 && code <= 0x06ED) ||
      code == 0x0640) {
    return null;
  }
  return switch (char) {
    'أ' || 'إ' || 'آ' || 'ٱ' || 'ٲ' || 'ٳ' => 'ا',
    'ة' => 'ه',
    'ى' => 'ي',
    'ؤ' => 'و',
    'ئ' => 'ي',
    'ء' => null,
    ' ' || '\n' || '\t' || '\r' => ' ',
    _ => char,
  };
}
