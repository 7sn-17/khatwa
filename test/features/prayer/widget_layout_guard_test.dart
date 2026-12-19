import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('widget layouts only use RemoteViews-allowed views', () {
    const allowed = {
      'FrameLayout',
      'LinearLayout',
      'ImageView',
      'TextView',
      'Chronometer',
    };
    final dir = Directory('tool/android_assets/res/layout');
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.uri.pathSegments.last.startsWith('widget_'))
        .toList();
    expect(files.length, 8);
    for (final file in files) {
      final xml = file.readAsStringSync();
      final tags = RegExp(r'<([A-Za-z][A-Za-z0-9_.-]*)')
          .allMatches(xml)
          .map((m) => m.group(1)!)
          .where((t) => t != '?xml')
          .toSet();
      for (final tag in tags) {
        expect(
          allowed.contains(tag),
          isTrue,
          reason: '${file.path}: <$tag> is not allowed in RemoteViews',
        );
      }
      expect(xml.contains('<Space'), isFalse, reason: file.path);
      expect(xml.contains('@+id/widget_root'), isTrue, reason: file.path);
    }
  });

  test('exactly eight resizable widget providers exist', () {
    final info = Directory('tool/android_assets/res/xml')
        .listSync()
        .whereType<File>()
        .where((f) => f.uri.pathSegments.last.startsWith('widget_info_'))
        .toList();
    expect(info.length, 8);
    for (final file in info) {
      final xml = file.readAsStringSync();
      expect(xml.contains('android:resizeMode="horizontal|vertical"'), isTrue);
      expect(xml.contains('targetCellWidth'), isTrue);
    }
    final manifest = File('tool/android_assets/manifest_widget_receivers.xml')
        .readAsStringSync();
    expect(RegExp('APPWIDGET_UPDATE').allMatches(manifest).length, 8);
  });
}
