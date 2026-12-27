import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/application/tafsir_providers.dart';
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/tafsir_source.dart';
import 'package:khatwa/features/mushaf/data/tafsir_store.dart';
import 'package:khatwa/features/mushaf/presentation/tafsir_sheet.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A bundle carrying the registry and one surah of two books.
class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.assets);

  final Map<String, String> assets;

  @override
  Future<ByteData> load(String key) async {
    final body = assets[key];
    if (body == null) throw StateError('missing asset: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(body)));
  }
}

final String _manifest = jsonEncode(<String, Object?>{
  'version': 1,
  'attribution': 'QuranEnc.com',
  'sources': <Map<String, Object?>>[
    <String, Object?>{
      'id': 'moyassar',
      'name': 'التفسير الميسر',
      'nameEn': 'Al-Muyassar',
      'shortName': 'الميسّر',
      'shortNameEn': 'Al-Muyassar',
      'publisher': 'مجمع الملك فهد لطباعة المصحف الشريف',
      'publisherEn': 'King Fahd Complex',
      'edition': 'إصدار ١.٠.٠',
      'editionEn': 'Version 1.0.0',
      'ayahCount': 6236,
      'default': true,
    },
    <String, Object?>{
      'id': 'mukhtasar',
      'name': 'المختصر في تفسير القرآن الكريم',
      'nameEn': 'Al-Mukhtasar',
      'shortName': 'المختصر',
      'shortNameEn': 'Al-Mukhtasar',
      'publisher': 'مركز تفسير للدراسات القرآنية',
      'publisherEn': 'Tafsir Center',
      'edition': 'نسخة 2026-12-16',
      'editionEn': 'Snapshot 2026-12-16',
      'ayahCount': 6236,
    },
  ],
});

final Map<String, String> _bundle = <String, String>{
  'assets/tafsir/manifest.json': _manifest,
  'assets/tafsir/moyassar/002.json': jsonEncode(<String, Object?>{
    'ayah': <String, Object?>{
      '1': 'تفسير الميسر للآية الأولى',
      '2': 'تفسير الميسر للآية الثانية',
    },
  }),
  'assets/tafsir/mukhtasar/002.json': jsonEncode(<String, Object?>{
    'ayah': <String, Object?>{'1': 'تفسير المختصر للآية الأولى'},
  }),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The sheet, over the fake registry.
  ///
  /// The reader's runtime is deliberately left unresolved (a future that never
  /// answers): in a widget test its storage lookup cannot resolve, and the
  /// sheet must still show the selected ayah's explanation — that is what
  /// the bundled books are for.
  Widget sheet({TextScaler textScaler = TextScaler.noScaling}) {
    final container = ProviderContainer(
      overrides: [
        tafsirStoreProvider.overrideWithValue(
          TafsirStore(bundle: _FakeBundle(_bundle)),
        ),
        qcfRuntimeProvider.overrideWith(
          (ref) => Completer<QcfRuntime>().future,
        ),
      ],
    );
    addTearDown(container.dispose);
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
        home: const Scaffold(
          body: TafsirSheet(locations: <String>['2:1', '2:2'], page: 2),
        ),
      ),
    );
  }

  /// Pumps the two reads (the registry, then the surah) without waiting on an
  /// animation that deliberately never ends.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('shows one ayah at a time with its tafsir and arrows', (
    tester,
  ) async {
    await tester.pumpWidget(sheet());
    await settle(tester);

    expect(find.text('التفسير'), findsOneWidget);
    expect(find.textContaining('البقرة'), findsWidgets);
    expect(find.text('الميسّر'), findsOneWidget);
    expect(find.text('المختصر'), findsOneWidget);
    expect(
      find.text('تفسير الميسر للآية الأولى', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.text('تفسير الميسر للآية الثانية', findRichText: true),
      findsNothing,
    );
    // The medallion and the page strip both show ayah 1; the strip also shows
    // every other ayah of the page (2), tappable.
    expect(find.text('1'), findsNWidgets(2));
    expect(find.text('2'), findsOneWidget);
    expect(find.byKey(const ValueKey('tafsir_page_ayah_2:1')), findsOneWidget);
    expect(find.byKey(const ValueKey('tafsir_page_ayah_2:2')), findsOneWidget);
    expect(find.textContaining('QuranEnc'), findsNothing);
    expect(find.text('النصّ كما نشره المصدر، بلا تعديل.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the next/previous arrows navigate ayahs in RTL order', (
    tester,
  ) async {
    await tester.pumpWidget(sheet());
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('tafsir_next')));
    await settle(tester);
    expect(
      find.text('تفسير الميسر للآية الأولى', findRichText: true),
      findsNothing,
    );
    expect(
      find.text('تفسير الميسر للآية الثانية', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('tafsir_previous')));
    await settle(tester);
    expect(
      find.text('تفسير الميسر للآية الأولى', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('the page ayah strip jumps directly to any ayah on the page', (
    tester,
  ) async {
    await tester.pumpWidget(sheet());
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('tafsir_page_ayah_2:2')));
    await settle(tester);
    expect(
      find.text('تفسير الميسر للآية الثانية', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('tafsir_page_ayah_2:1')));
    await settle(tester);
    expect(
      find.text('تفسير الميسر للآية الأولى', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a book with no tafsir for an ayah says so, quietly', (
    tester,
  ) async {
    await tester.pumpWidget(sheet());
    await settle(tester);

    await tester.tap(find.text('المختصر'));
    await settle(tester);

    expect(
      find.text('تفسير المختصر للآية الأولى', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('tafsir_next')));
    await settle(tester);
    expect(
      find.text('لا يتوفر تفسير لهذه الآية في هذا الكتاب.'),
      findsOneWidget,
    );
  });

  testWidgets('switching the book keeps the current ayah and its neighbours', (
    tester,
  ) async {
    await tester.pumpWidget(sheet());
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('tafsir_next')));
    await settle(tester);
    expect(
      find.text('تفسير الميسر للآية الثانية', findRichText: true),
      findsOneWidget,
    );

    await tester.tap(find.text('المختصر'));
    await settle(tester);
    expect(
      find.text('تفسير الميسر للآية الثانية', findRichText: true),
      findsNothing,
    );
    expect(
      find.text('لا يتوفر تفسير لهذه الآية في هذا الكتاب.'),
      findsOneWidget,
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsNWidgets(2));
  });

  testWidgets('shared tafsir text includes the ayah and names the book', (
    tester,
  ) async {
    await tester.pumpWidget(sheet());
    await settle(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(TafsirSheet)));
    final manifest = TafsirManifest.fromJson(
      jsonDecode(_manifest) as Map<String, Object?>,
    );
    const entry = TafsirAyah(
      location: '2:1',
      surah: 2,
      ayah: 1,
      words: <QcfAyahWord>[
        QcfAyahWord(page: 2, glyphs: '\uF001', text: 'بِسْمِ'),
        QcfAyahWord(page: 2, glyphs: '\uF002', text: 'ٱللَّهِ'),
      ],
      tafsir: 'تفسير المختصر للآية الأولى',
    );
    final text = tafsirShareText(
      l10n: l10n,
      arabic: true,
      entry: entry,
      manifest: manifest,
      sourceId: 'mukhtasar',
    );
    expect(
      text,
      'سورة البقرة، الآية 1\n\n'
      '﴿بِسْمِ ٱللَّهِ﴾\n\n'
      'التفسير المختصر:\n'
      'تفسير المختصر للآية الأولى\n\n'
      'من تطبيق خطوة',
    );
    expect(text, isNot(contains('QuranEnc')));
    expect(text, isNot(contains('مركز تفسير')));
    expect(text, isNot(contains('إصدار')));
    expect(text, isNot(contains('النصّ كما')));
  });

  testWidgets('a large system font wraps, it never overflows', (tester) async {
    await tester.pumpWidget(sheet(textScaler: const TextScaler.linear(2)));
    await settle(tester);

    expect(find.text('الميسّر'), findsOneWidget);
    expect(find.text('المختصر'), findsOneWidget);
    expect(
      find.text('تفسير الميسر للآية الأولى', findRichText: true),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  test('long ayahs scale smoothly down while short ayahs keep full size', () {
    expect(tafsirAyahFontSize('سورة قصيرة'), 27.5);
    double atLength(int n) => tafsirAyahFontSize(List.filled(n, 'ا').join());
    expect(atLength(40), 27.5);
    expect(atLength(340), 16.0);
    expect(atLength(1216), 16.0);
    final samples = <double>[
      for (final n in <int>[60, 100, 160, 220, 300, 340]) atLength(n),
    ];
    expect(samples.first, lessThan(27.5));
    for (var i = 1; i < samples.length; i++) {
      expect(samples[i], lessThanOrEqualTo(samples[i - 1]));
    }
    // Al-Baqarah 212 is about 200 characters: clearly smaller than short
    // ayahs, still above the long-ayah floor; Ayat al-Kursi (~430) reaches it.
    expect(atLength(200), inInclusiveRange(18, 24));
    expect(atLength(430), 16.0);
  });
}
