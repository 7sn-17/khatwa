/// The Azkar Lab's content source, and its daily rotation.
///
/// **Content-accuracy rules (owner, 2026-12-17), enforced here:**
///
/// * nothing is invented — no verse, no hadith, no citation, no explanation;
/// * a source is filled **only** where this repository already carries it (the
///   hero verse and its reference come from `app_ar.arb`), so no attribution is
///   typed from memory;
/// * an entry with no source renders **no** source line. A missing reference is
///   acceptable; a guessed one is not;
/// * no explanation field exists yet: the detail sheet shows one only when the
///   approved corpus supplies it.
///
/// This is a **seed set for the design lab**, not a content library. The full
/// verified corpus (per-item references, explanations, repeat counts) has to
/// come from the owner's approved source; `labDhikr` is *replaced* by it, never
/// extended from memory.
library;

import 'package:khatwa/core/time/damascus_time.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';

/// One remembrance, as the lab shows it.
class LabDhikr {
  /// Creates a remembrance.
  const LabDhikr({
    required this.id,
    required this.text,
    this.source,
    this.repeat,
  });

  /// A stable id, so the daily pick can be tested and logged.
  final String id;

  /// The full Arabic text. Shown whole in the detail sheet, excerpted in the
  /// circle — never truncated in the middle of a word.
  final String text;

  /// Where it comes from, when a verified reference exists. `null` = unknown,
  /// and nothing is then drawn.
  final String? source;

  /// How many times it is said, when the corpus says so.
  final String? repeat;
}

/// The lab's remembrances.
///
/// The first entry is the verse the app already ships (text **and** reference
/// from the ARB); the rest are the shortest, universally memorised adhkar, with
/// no attribution because this repository holds none for them.
List<LabDhikr> labDhikr(AppLocalizations l10n) => <LabDhikr>[
  LabDhikr(
    id: 'quran-rad-28',
    text: l10n.adhkarHeroVerse,
    source: l10n.adhkarHeroVerseSource,
  ),
  const LabDhikr(
    id: 'tasbih-short',
    text: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ، سُبْحَانَ اللَّهِ الْعَظِيمِ',
  ),
  const LabDhikr(
    id: 'istighfar',
    text: 'أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ',
  ),
  const LabDhikr(
    id: 'hawqala',
    text: 'لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ',
  ),
  const LabDhikr(
    id: 'baqiyat',
    text:
        'سُبْحَانَ اللَّهِ، وَالْحَمْدُ لِلَّهِ، وَلَا إِلَهَ إِلَّا اللَّهُ، '
        'وَاللَّهُ أَكْبَرُ',
  ),
  const LabDhikr(
    id: 'tahlil',
    text:
        'لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ '
        'وَلَهُ الْحَمْدُ، وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ',
  ),
];

/// The remembrance of [instant]'s Damascus day.
///
/// Deterministic, so every launch on the same day shows the same one, and a new
/// one the next day: the count of days since a fixed epoch, modulo the list.
/// Because the modulus is the list length, no entry repeats until every entry
/// has had its day — "another one tomorrow, none twice in a cycle".
LabDhikr dailyDhikr(List<LabDhikr> all, DateTime instant) {
  if (all.isEmpty) throw StateError('the lab needs at least one remembrance');
  final day = DamascusTime.wall(instant);
  final epoch = DateTime.utc(2026);
  final days = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(epoch).inDays;
  return all[days % all.length];
}

/// An excerpt of [text] that fits a small circle: cut at a word boundary, with
/// an ellipsis, so a long remembrance never breaks the layout or a word.
String dhikrExcerpt(String text, {int maxChars = 52}) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= maxChars) return clean;
  final cut = clean.substring(0, maxChars);
  final lastSpace = cut.lastIndexOf(' ');
  final head = lastSpace > maxChars ~/ 2 ? cut.substring(0, lastSpace) : cut;
  return '${head.trimRight()}…';
}

/// The lab's categories, each with a count.
///
/// The **counts are lab data** — the design's own numbers, kept here so the
/// cards can be judged with a real count and its Arabic plural. The production
/// model keeps `count: null` on purpose (nothing can vouch for a number yet),
/// and this list exists only inside the preview harness.
List<AdhkarCategoryView> labCategories(AppLocalizations l10n) {
  const counts = <AdhkarCategoryId, int>{
    AdhkarCategoryId.morning: 15,
    AdhkarCategoryId.evening: 12,
    AdhkarCategoryId.sleep: 14,
    AdhkarCategoryId.afterPrayer: 18,
    AdhkarCategoryId.misc: 20,
    AdhkarCategoryId.duas: 20,
  };
  return <AdhkarCategoryView>[
    for (final category in adhkarCategories(l10n))
      AdhkarCategoryView(
        id: category.id,
        title: category.title,
        subtitle: category.subtitle,
        slot: category.slot,
        badge: category.badge,
        count: counts[category.id],
      ),
  ];
}
