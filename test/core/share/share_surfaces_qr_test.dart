import 'dart:io';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:khatwa/core/share/share_qr_badge.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_share_image.dart';
import 'package:khatwa/features/mushaf/presentation/share_ayah_card.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/khatmah/certificate_sheet.dart';
import 'package:material_ui/material_ui.dart';

(int, int) _pngSize(Uint8List bytes) {
  expect(isCompletePng(bytes), isTrue);
  final width = bytes[16] << 24 | bytes[17] << 16 | bytes[18] << 8 | bytes[19];
  final height = bytes[20] << 24 | bytes[21] << 16 | bytes[22] << 8 | bytes[23];
  return (width, height);
}

const List<String> _shareImageSources = <String>[
  'lib/features/azkar_lab/reading/adhkar_share_image.dart',
  'lib/features/mushaf/presentation/share_ayah_card.dart',
  'lib/features/prayer/presentation/prayer_share_image.dart',
  'lib/ui/screens/khatmah/certificate_sheet.dart',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every share image builder paints the unified QR badge', () {
    for (final path in _shareImageSources) {
      final source = File(path).readAsStringSync();
      expect(
        source.contains('core/share/share_qr_badge.dart'),
        isTrue,
        reason: '$path imports the QR badge',
      );
      expect(
        source.contains('paintShareQrBadge') ||
            source.contains('ShareQrBadge('),
        isTrue,
        reason: '$path draws the QR badge',
      );
    }
  });

  test('share image surfaces no longer attach captions or subjects', () {
    final certificate = File('lib/ui/screens/khatmah/certificate_sheet.dart')
        .readAsStringSync();
    expect(certificate.contains('certificateShareSubject'), isFalse);
    final ayah = File('lib/features/mushaf/presentation/qcf_page_view.dart')
        .readAsStringSync();
    expect(ayah.contains('subject: reference'), isFalse);
    final page = File(
      'lib/features/mushaf/presentation/mushaf_reader_screen.dart',
    ).readAsStringSync();
    expect(page.contains('subject: l10n.readerPageOf'), isFalse);
  });

  test('the QR change adds no plugin, native code or new asset', () {
    final encoder = File('lib/core/share/qr_code.dart').readAsStringSync();
    expect(
      RegExp(r'^import\s', multiLine: true).hasMatch(encoder),
      isFalse,
      reason: 'the encoder is pure Dart with no imports at all',
    );
    final painter = File('lib/core/share/share_qr_badge.dart')
        .readAsStringSync();
    expect(painter.contains('dart:io'), isFalse);
    expect(painter.contains('flutter_patcher'), isFalse);
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(RegExp(r'\bqr(?:_flutter)?\s*:').hasMatch(pubspec), isFalse);
    final lock = File('pubspec.lock').readAsStringSync();
    expect(lock.contains('qr_flutter'), isFalse);
    expect(lock.contains('qr:'), isFalse);
  });

  testWidgets('the ayah card renders a taller complete PNG with the badge', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('khatwa_ayah_qr_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = await tester.runAsync(
      () => MushafAyahCard.render(
        glyphs: 'قل هو الله أحد',
        fontFamily: 'IBM Plex Sans Arabic',
        reference: 'الإخلاص 1',
        theme: readerThemeGreen,
        directoryProvider: () async => dir,
      ),
    );
    expect(file, isNotNull);
    final bytes = file!.readAsBytesSync();
    final (width, height) = _pngSize(bytes);
    expect(width, MushafAyahCard.width.round());
    expect(height, greaterThanOrEqualTo(MushafAyahCard.minHeight));
    expect(file.path, endsWith('/share/khatwa-ayah.png'));
  });

  test('the ayah card follows every reader appearance with a tiny QR', () {
    expect(MushafAyahCard.qrSize, lessThan(100));
    expect(kReaderThemes, hasLength(16));
    for (final theme in kReaderThemes) {
      expect(MushafAyahCard.backgroundFor(theme), theme.bg, reason: theme.id);
      expect(MushafAyahCard.inkFor(theme), theme.ink, reason: theme.id);
      expect(MushafAyahCard.accentFor(theme), theme.accent, reason: theme.id);
      expect(
        MushafAyahCard.qrPaletteFor(theme),
        theme.isDark ? ShareQrPalette.dark : ShareQrPalette.khatwa,
        reason: theme.id,
      );
    }
  });

  testWidgets('the page share is the clean page with no footer or QR', (
    tester,
  ) async {
    final source = File(
      'lib/features/mushaf/presentation/mushaf_share_image.dart',
    ).readAsStringSync();
    expect(source.contains('share_qr_badge'), isFalse);
    expect(source.contains('paintShareQrBadge'), isFalse);
    expect(source.contains('footerHeight'), isFalse);
    final dir = Directory.systemTemp.createTempSync('khatwa_page_share_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: const SizedBox(
              width: 400,
              height: 520,
              child: ColoredBox(color: Color(0xFFFBF7EE)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final file = await tester.runAsync(
      () => renderPageForSharing(
        key,
        page: 7,
        pixelRatio: 1,
        directoryProvider: () async => dir,
      ),
    );
    expect(file, isNotNull);
    final bytes = file!.readAsBytesSync();
    final (width, height) = _pngSize(bytes);
    expect(width, 400);
    // Exactly the captured page: no footer, margin or badge is appended.
    expect(height, 520);
    expect(file.parent.path, dir.path);
    expect(file.path, contains('khatwa-page-'));
    expect(file.path, endsWith('.png'));
    expect(file.existsSync(), isTrue);
  });

  testWidgets('the certificate artwork carries the QR badge and share is PNG '
      'only', (tester) async {
    const data = CertificateData(
      group: 'رفقة القرآن',
      number: 2,
      pages: 604,
      pagesPerDay: 4,
      memberCount: 1,
      members: <CertificateMember>[
        CertificateMember(name: 'أحمد', pagesRead: 151, completed: true),
      ],
    );
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.73, 800.73),
        splitScreenMode: true,
        builder: (context, _) => MaterialApp(
          theme: AppTheme.light,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const Scaffold(
            body: SingleChildScrollView(child: CertificateSheet(data: data)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('certificate_qr')),
      findsOneWidget,
    );
    expect(find.byType(ShareQrBadge), findsOneWidget);
    expect(find.text('رفقة القرآن'), findsOneWidget);

    final params = CertificateSheet.shareParamsFor(
      File('/tmp/khatwa_certificate_2_test.png'),
    );
    expect(params.files, hasLength(1));
    expect(params.files!.single.mimeType, 'image/png');
    expect(params.text, isNull);
    expect(params.subject, isNull);
    expect(params.title, isNull);
  });
}
