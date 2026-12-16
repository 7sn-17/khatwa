import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/adhkar_preview/lab/lab_content.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';

/// The Azkar Lab's content rules, held down without a widget tree.
void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('ar'));
  });

  test('the corpus is real wordings, with no invented attribution', () {
    final all = labDhikr(l10n);
    expect(all.length, greaterThan(3), reason: 'a rotation needs a set');
    for (final dhikr in all) {
      expect(dhikr.text.trim(), isNotEmpty);
      expect(dhikr.text, isNot(contains('تجريب')));
    }
    // Only the verse the app already ships carries a reference; nothing else
    // may claim one (owner, 2026-12-17: never guess a citation).
    final withSource = all.where((d) => d.source != null).toList();
    expect(withSource, hasLength(1));
    expect(withSource.single.id, 'quran-rad-28');
    expect(withSource.single.source, l10n.adhkarHeroVerseSource);
  });

  test('the same Damascus day always picks the same remembrance', () {
    final all = labDhikr(l10n);
    final morning = DateTime.utc(2026, 12, 17, 4);
    final evening = DateTime.utc(2026, 12, 17, 20);
    expect(
      dailyDhikr(all, morning).id,
      dailyDhikr(all, evening).id,
      reason: 'one day, one remembrance — whatever the hour',
    );
  });

  test('the next day moves on, and a full cycle shows each one once', () {
    final all = labDhikr(l10n);
    final seen = <String>{};
    for (var day = 0; day < all.length; day++) {
      final pick = dailyDhikr(all, DateTime.utc(2026, 12, 17 + day, 9));
      expect(seen.add(pick.id), isTrue, reason: 'no repeat inside a cycle');
    }
    expect(seen, hasLength(all.length));
    // …and the day after the cycle starts again from the first pick.
    expect(
      dailyDhikr(all, DateTime.utc(2026, 12, 17, 9)).id,
      dailyDhikr(all, DateTime.utc(2026, 12, 17 + all.length, 9)).id,
    );
  });

  test('an excerpt cuts on a word, with an ellipsis', () {
    const long =
        'لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ '
        'الْمُلْكُ وَلَهُ الْحَمْدُ';
    final short = dhikrExcerpt(long, maxChars: 30);
    expect(short.length, lessThanOrEqualTo(31));
    expect(short, endsWith('…'));
    expect(short, isNot(contains('  ')));
    // A word never loses its last letter without the ellipsis taking over.
    expect(long.startsWith(short.replaceAll('…', '')), isTrue);
    // A text that already fits is left exactly as it is.
    expect(
      dhikrExcerpt('سُبْحَانَ اللَّهِ', maxChars: 30),
      'سُبْحَانَ اللَّهِ',
    );
  });

  test('the category counts are the lab data, and the labels pluralise', () {
    final categories = labCategories(l10n);
    expect(categories, hasLength(6));
    expect(labDhikr(l10n), isNotEmpty);
    for (final category in categories) {
      expect(category.count, isNotNull);
      expect(adhkarCountLabel(l10n, category), contains('${category.count}'));
    }
    // «15 ذكرًا» / «20 دعاءً», not a bare number.
    expect(adhkarCountLabel(l10n, categories.first), contains('ذكرًا'));
    expect(adhkarCountLabel(l10n, categories.last), contains('دعاءً'));
  });

  test('the rotating corpus keeps the short tasbih wording intact', () {
    final tasbih = labDhikr(l10n)
        .firstWhere((dhikr) => dhikr.id == 'tasbih-short');
    expect(
      tasbih.text,
      'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ، سُبْحَانَ اللَّهِ الْعَظِيمِ',
    );
  });

  test('the action bar arrow is the right-pointing glyph', () {
    expect(Lu.chevronRight, isNot(Lu.chevronLeft));
  });
}
