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
    expect(files.length, 9);
    for (final file in files) {
      final xml = file.readAsStringSync();
      final tags = RegExp('<([A-Za-z][A-Za-z0-9_.-]*)')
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

  test('exactly nine resizable widget providers exist', () {
    final info = Directory('tool/android_assets/res/xml')
        .listSync()
        .whereType<File>()
        .where((f) => f.uri.pathSegments.last.startsWith('widget_info_'))
        .toList();
    expect(info.length, 9);
    for (final file in info) {
      final xml = file.readAsStringSync();
      expect(xml.contains('android:resizeMode="horizontal|vertical"'), isTrue);
      expect(xml.contains('targetCellWidth'), isTrue);
    }
    final manifest = File('tool/android_assets/manifest_widget_receivers.xml')
        .readAsStringSync();
    expect(RegExp('APPWIDGET_UPDATE').allMatches(manifest).length, 9);
    final strings = File('tool/android_assets/res/values/strings_widget.xml')
        .readAsStringSync();
    for (final file in info) {
      final xml = file.readAsStringSync();
      expect(xml.contains('@string/'), isTrue);
      // Provider metadata is referenced through @string, never literal Arabic.
      expect(
        RegExp(r'android:(label|description)="[^@]').hasMatch(xml),
        isFalse,
        reason: file.path,
      );
      final names = RegExp(r'@string/([A-Za-z0-9_]+)')
          .allMatches(xml)
          .map((m) => m.group(1)!);
      for (final name in names) {
        expect(strings.contains('name="$name"'), isTrue, reason: name);
      }
      final layout = RegExp(r'@layout/([A-Za-z0-9_]+)').firstMatch(xml)!;
      expect(
        File('tool/android_assets/res/layout/${layout.group(1)}.xml')
            .existsSync(),
        isTrue,
      );
    }
  });
}
