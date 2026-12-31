import 'dart:io';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_download_service.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack_store.dart';
import 'package:khatwa/features/mushaf/data/qcf_text_index.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_reader_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A constrained widget-test harness: real page data and fonts, software
/// frame pipeline, and the reader's real pager/chrome. It prints the wall
/// time of each of the first twelve 16 ms frames of a slow drag (the first
/// 192 ms), so the same measurement can be compared before and after a fix.
class _MemoryFontStore extends QcfPackStore {
  _MemoryFontStore(super.directory, this._bytes)
    : super(expected: const <int, QcfFontEntry>{});

  final Uint8List _bytes;

  @override
  bool hasPage(int page) => true;

  @override
  Future<Uint8List?> fontBytes(int page) async => _bytes;

  @override
  QcfPackStats stats() =>
      const QcfPackStats(installed: 604, total: 604, bytes: 0);
}

class _NoopHost implements QcfServiceHost {
  @override
  void listen({
    required VoidCallback onPause,
    required VoidCallback onResume,
    required VoidCallback onCancel,
  }) {}

  @override
  Future<void> start({
    required String title,
    required String text,
    required int progress,
    required bool paused,
  }) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<bool> update({
    required int progress,
    required bool paused,
    String? text,
  }) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('slow drag first-200ms frame build benchmark', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final dir = Directory.systemTemp.createTempSync('khatwa_bench_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bytes = File(
      'assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Regular.ttf',
    ).readAsBytesSync();
    final data = QcfData();
    for (var page = 1; page <= 6; page++) {
      await data.page(page);
    }
    final store = _MemoryFontStore(dir, bytes);
    final downloader = QcfDownloader(store);
    final runtime = QcfRuntime(
      data: data,
      store: store,
      downloader: downloader,
      fonts: QcfFontLoader((page) async => bytes),
      service: QcfServiceNotifier(downloader: downloader, host: _NoopHost()),
      index: QcfTextIndex(data),
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentUserProvider.overrideWithValue(null),
        qcfRuntimeProvider.overrideWith(
          (ref) => Future<QcfRuntime>.syncValue(runtime),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('ar'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: MushafReaderScreen(initialPage: 3),
        ),
      ),
    );
    // Let the page, images and neighbours settle and warm before the drag.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));
    // Flush the engine's asynchronous system-font notification before the
    // measured drag and before teardown so no transient callback leaks.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await tester.pump();

    final width = tester.getSize(find.byType(PageView)).width;
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PageView)),
    );
    final times = <int>[];
    for (var frame = 0; frame < 12; frame++) {
      final watch = Stopwatch()..start();
      await gesture.moveBy(Offset(width * 0.015, 0));
      await tester.pump(const Duration(milliseconds: 16));
      watch.stop();
      times.add(watch.elapsedMicroseconds);
    }
    expect(find.byType(PageView), findsOneWidget);
    final sorted = <int>[...times]..sort();
    final average = times.reduce((a, b) => a + b) ~/ times.length;
    final p90 =
        sorted[(sorted.length * 0.9).floor().clamp(0, sorted.length - 1)];
    // The benchmark prints its measurement line for CI comparison.
    // ignore: avoid_print
    print(
      'BENCH_SLOW_DRAG_FIRST_200MS_US=$times '
      'avg=$average p90=$p90 max=${sorted.last}',
    );
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(seconds: 5));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 500));
    downloader.dispose();
    runtime.service.dispose();
  });
}
