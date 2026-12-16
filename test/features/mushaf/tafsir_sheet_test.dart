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
  /// sheet must still show every selected ayah's explanation — that is what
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
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  testWidgets('every selected ayah gets its reference and its tafsir', (
    tester,
  ) async {
    await tester.pumpWidget(sheet());
    await settle(tester);

    expect(find.text('البقرة 1'), findsOneWidget);
    expect(find.text('البقرة 2'), findsOneWidget);
    expect(find.text('تفسير الميسر للآية الأولى'), findsOneWidget);
    expect(find.text('تفسير الميسر للآية الثانية'), findsOneWidget);
    // The book's publisher and edition, and where the text was published.
    expect(
      find.text(
        'مجمع الملك فهد لطباعة المصحف الشريف · إصدار ١.٠.٠ · QuranEnc.com',
      ),
      findsOneWidget,
    );
    expect(find.text('النصّ كما نشره المصدر، بلا تعديل.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a book with no tafsir for an ayah says so, quietly', (
    tester,
  ) async {
    await tester.pumpWidget(sheet());
    await settle(tester);

    await tester.tap(find.text('المختصر في تفسير القرآن الكريم'));
    await settle(tester);

    expect(find.text('تفسير المختصر للآية الأولى'), findsOneWidget);
    expect(
      find.text('لا يتوفر تفسير لهذه الآية في هذا الكتاب.'),
      findsOneWidget,
    );
  });

  testWidgets('switching the book keeps the whole selection', (tester) async {
    await tester.pumpWidget(sheet());
    await settle(tester);

    expect(find.text('تفسير الميسر للآية الأولى'), findsOneWidget);
    await tester.tap(find.text('المختصر في تفسير القرآن الكريم'));
    await settle(tester);

    // The other book's text, and neither selected ayah lost.
    expect(find.text('تفسير الميسر للآية الأولى'), findsNothing);
    expect(find.text('تفسير المختصر للآية الأولى'), findsOneWidget);
    expect(find.text('البقرة 1'), findsOneWidget);
    expect(find.text('البقرة 2'), findsOneWidget);
    expect(
      find.text(
        'مركز تفسير للدراسات القرآنية · نسخة 2026-12-16 · QuranEnc.com',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a large system font wraps, it never truncates', (tester) async {
    await tester.pumpWidget(sheet(textScaler: const TextScaler.linear(2)));
    await settle(tester);

    // The book names are long on purpose: the picker must show them whole.
    expect(find.text('المختصر في تفسير القرآن الكريم'), findsOneWidget);
    expect(find.text('تفسير الميسر للآية الأولى'), findsOneWidget);
    expect(find.text('البقرة 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
