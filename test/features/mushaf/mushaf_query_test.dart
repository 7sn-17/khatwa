import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/qcf_text_index.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/l10n/app_localizations.dart';

/// The Mushaf tab's one search field, and the several kinds of question it
/// answers (owner, 2026-12-17: «أريد البحث عن آية يدعم عدّة أنواع»).
///
/// The rule is a pure function — `parseMushafQuery` — so it is held down here,
/// without a screen, and the tab and the reader cannot drift apart.
void main() {
  // The app's own names, in the app's own language, through the app's own
  // delegate: the parser matches against exactly the list the tab hands it, so
  // this file cannot pass against a fixture the app does not ship.
  late List<String> names;
  setUpAll(() async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    names = mushafSurahNames(l10n);
  });

  MushafQuery parse(String raw) => parseMushafQuery(raw, names: names);

  group('the normaliser', () {
    test('ignores diacritics, hamzas, ta marbuta and alef maqsura', () {
      expect(
        normalizeArabicForSearch('ٱللَّهِ'),
        normalizeArabicForSearch('الله'),
      );
      expect(
        normalizeArabicForSearch('ألحَمدُ'),
        normalizeArabicForSearch('الحمد'),
      );
      expect(
        normalizeArabicForSearch('قرآن'),
        normalizeArabicForSearch('قران'),
      );
      expect(
        normalizeArabicForSearch('صلاة'),
        normalizeArabicForSearch('صلاه'),
      );
      expect(
        normalizeArabicForSearch('موسى'),
        normalizeArabicForSearch('موسي'),
      );
    });

    test('reads Arabic-Indic and Persian digits as Latin ones', () {
      expect(normalizeArabicForSearch('٢٥٥'), '255');
      expect(normalizeArabicForSearch('۲۵۵'), '255');
      expect(normalizeArabicForSearch('البقرة ٢٥٥'), 'البقره 255');
    });

    test('folds Latin to one case, so a reference has one spelling', () {
      expect(normalizeArabicForSearch('BaQaRaH'), 'baqarah');
      expect(
        normalizeArabicForSearch('yasin'),
        normalizeArabicForSearch('YASIN'),
      );
    });
  });

  group('a reference', () {
    test('«البقرة ٢٥٥» is āyah 255 of al-Baqarah', () {
      final query = parse('البقرة ٢٥٥');
      expect(query, isA<MushafAyahQuery>());
      expect((query as MushafAyahQuery).location, '2:255');
    });

    test('the same āyah, however it is written', () {
      for (final raw in <String>[
        'البقرة ٢٥٥',
        'البقرة 255',
        '2 255',
        '2:255',
        '٢:٢٥٥',
        '2 : 255',
        'سورة البقرة آية ٢٥٥',
        'البقرة آية ٢٥٥',
        'آية ٢٥٥ من البقرة',
        '٢٥٥ البقرة',
        'البقرة:٢٥٥',
      ]) {
        final query = parse(raw);
        expect(
          query,
          isA<MushafAyahQuery>(),
          reason: '«$raw» must be one āyah',
        );
        expect((query as MushafAyahQuery).location, '2:255', reason: raw);
      }
    });

    test('a beginning of a name is enough, but never one letter', () {
      expect((parse('البقر ٥') as MushafAyahQuery).location, '2:5');
      // One letter is nobody's name: it stays text for the index.
      expect(parse('ب ٥'), isA<MushafTextQuery>());
    });

    test('an āyah the surah does not have is not a reference', () {
      // Al-Fātiḥa has seven āyāt; «٩» is text, not a jump into nothing.
      expect(parse('الفاتحة ٩'), isA<MushafTextQuery>());
      expect(parse('الفاتحة ٧'), isA<MushafAyahQuery>());
    });
  });

  group('a surah, a juz and a page', () {
    test('a surah by name or number', () {
      expect((parse('البقرة') as MushafSurahQuery).surah, 2);
      expect((parse('يس') as MushafSurahQuery).surah, 36);
      expect((parse('رقم ٣٦') as MushafSurahQuery).surah, 36);
      expect((parse('36') as MushafSurahQuery).surah, 36);
      // Folded: no hamza, no diacritics, no ta marbuta.
      expect((parse('أَلْبَقَرَةِ') as MushafSurahQuery).surah, 2);
      expect((parse('البقره') as MushafSurahQuery).surah, 2);
      // An exact name wins over a longer one that begins with it: «الحج» is 22,
      // not al-Ḥijr (15).
      expect((parse('الحج') as MushafSurahQuery).surah, 22);
      expect((parse('الحجر') as MushafSurahQuery).surah, 15);
      // «رقم» is a word a member adds around nothing but a number.
      expect((parse('رقم ٣٦') as MushafSurahQuery).surah, 36);
    });

    test('a juz by keyword', () {
      for (final raw in <String>['الجزء ٣', 'جزء ٣', 'الجزء 3', 'الجزء ۳']) {
        final query = parse(raw);
        expect(query, isA<MushafJuzQuery>(), reason: raw);
        expect((query as MushafJuzQuery).juz, 3);
        expect(query.startPage, kMushafAjza[2].startPage);
      }
      // Out of range is text, never a jump.
      expect(parse('الجزء ٣١'), isA<MushafTextQuery>());
    });

    test('a page by keyword, and by a bare number above the surahs', () {
      expect((parse('صفحة ٣٠٠') as MushafPageQuery).page, 300);
      expect((parse('ص ٣٠٠') as MushafPageQuery).page, 300);
      expect((parse('300') as MushafPageQuery).page, 300);
      // 114 and below is the surah list's own convention.
      expect(parse('114'), isA<MushafSurahQuery>());
    });
  });

  group('words', () {
    test('anything else is text, folded for the index', () {
      final query = parse('ٱلْحَمْدُ');
      expect(query, isA<MushafTextQuery>());
      expect((query as MushafTextQuery).terms, 'الحمد');
    });

    test('a word that is also a surah name keeps both meanings', () {
      // «الرحمن» is a surah and a word in hundreds of āyāt. The parser answers
      // the surah — the tab filters its list by it — and the tab still runs the
      // text search beside it, which is exactly what it did before this round.
      expect(parse('الرحمن'), isA<MushafSurahQuery>());
      expect((parse('الرحمن') as MushafSurahQuery).surah, 55);
      // The text search itself is untouched by that: the words are words.
      expect(
        (parse('الرحمن الرحيم') as MushafTextQuery).terms,
        'الرحمن الرحيم',
      );
    });

    test('an empty field is an empty text query, never a crash', () {
      expect(parse(''), isA<MushafTextQuery>());
      expect(parse('   '), isA<MushafTextQuery>());
      expect(parse(':'), isA<MushafTextQuery>());
    });
  });

  test('every surah name the app shows parses to its own surah', () {
    // A property, not a sample: it is what catches a name of more than one
    // word («آل عمران») and any name a future edit to the ARB might break.
    for (var surah = 1; surah <= 114; surah++) {
      final query = parse(names[surah - 1]);
      expect(
        query,
        isA<MushafSurahQuery>(),
        reason: '«${names[surah - 1]}» must be surah $surah',
      );
      expect((query as MushafSurahQuery).surah, surah);
    }
  });
}
