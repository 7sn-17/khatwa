import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/presentation/prayer_share_image.dart';

void main() {
  final data = PrayerShareData(
    dateLabel: 'الجمعة، ٢٦ ديسمبر ٢٠٢٦',
    hijriLabel: '١٥ رجب ١٤٤٨ هـ',
    location: 'معرة مصرين',
    appName: 'خطوة',
    times: <Prayer, DateTime>{
      Prayer.fajr: _at(5, 12),
      Prayer.dhuhr: _at(12, 34),
      Prayer.asr: _at(15, 20),
      Prayer.maghrib: _at(17, 41),
      Prayer.isha: _at(19, 2),
    },
  );

  testWidgets('renders a complete, high-resolution PNG offline', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('khatwa_prayer_share_');
    addTearDown(() => dir.deleteSync(recursive: true));

    final file = await tester.runAsync(
      () => PrayerTimesShare.render(
        data: data,
        directoryProvider: () async => dir,
      ),
    );
    expect(file, isNotNull);
    final bytes = file!.readAsBytesSync();
    expect(bytes.length, greaterThan(1000));
    // PNG signature + complete IEND chunk.
    expect(bytes.sublist(0, 8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
    expect(bytes.sublist(bytes.length - 8), <int>[
      73,
      69,
      78,
      68,
      174,
      66,
      96,
      130,
    ]);
    // IHDR width/height (big-endian bytes 16..23).
    final width =
        bytes[16] << 24 | bytes[17] << 16 | bytes[18] << 8 | bytes[19];
    final height =
        bytes[20] << 24 | bytes[21] << 16 | bytes[22] << 8 | bytes[23];
    expect(width, PrayerTimesShare.width.round());
    expect(height, PrayerTimesShare.height.round());
  });

  test('a failed render returns null instead of a partial image', () async {
    final file = await PrayerTimesShare.render(
      data: data,
      directoryProvider: () async => throw const FileSystemException('no dir'),
    );
    expect(file, isNull);
  });

  test('share payload is the PNG alone with no caption or subject', () {
    final file = File('/tmp/khatwa_prayer_times_test.png');
    final params = PrayerTimesShare.shareParamsFor(file);
    expect(params.files, isNotNull);
    expect(params.files, hasLength(1));
    expect(params.files!.single.path, file.path);
    expect(params.files!.single.mimeType, 'image/png');
    expect(params.text, isNull);
    expect(params.subject, isNull);
    expect(params.title, isNull);
  });
}

DateTime _at(int hour, int minute) => DateTime(2026, 12, 26, hour, minute);
