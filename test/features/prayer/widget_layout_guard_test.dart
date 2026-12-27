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
    final strings = File('tool/android_assets/res/values/strings_widget.xml')
        .readAsStringSync();
    for (final file in info) {
      final xml = file.readAsStringSync();
      expect(xml.contains('@string/'), isTrue);
      // Provider metadata is referenced through @string, never literal Arabic.
      expect(
        RegExp('android:(label|description)="[^@]').hasMatch(xml),
        isFalse,
        reason: file.path,
      );
      final names = RegExp('@string/([A-Za-z0-9_]+)')
          .allMatches(xml)
          .map((m) => m.group(1)!);
      for (final name in names) {
        expect(strings.contains('name="$name"'), isTrue, reason: name);
      }
      final layout = RegExp('@layout/([A-Za-z0-9_]+)').firstMatch(xml)!;
      expect(
        File('tool/android_assets/res/layout/${layout.group(1)}.xml')
            .existsSync(),
        isTrue,
      );
    }
  });
  test('the nine position is the time-date circle, not the date card', () {
    expect(
      File('tool/android_assets/res/layout/widget_time_date.xml').existsSync(),
      isTrue,
    );
    expect(
      File('tool/android_assets/res/layout/widget_date.xml').existsSync(),
      isFalse,
    );
    final manifest = File('tool/android_assets/manifest_widget_receivers.xml')
        .readAsStringSync();
    expect(manifest, contains('.KhatwaWidgetTimeDate'));
    expect(manifest, isNot(contains('.KhatwaWidgetDate')));
    final kotlin = File('tool/android_assets/kotlin/KhatwaWidgets.kt')
        .readAsStringSync();
    expect(kotlin, contains('"timeDate" to KhatwaWidgetTimeDate::class.java'));
    expect(kotlin, isNot(contains('KhatwaWidgetDate')));
  });

  test('countdown chips keep their rounded XML shape when tinted', () {
    for (final name in <String>[
      'glass_bar',
      'grid',
      'grid_image',
      'list',
      'arc',
    ]) {
      final xml = File('tool/android_assets/res/layout/widget_$name.xml')
          .readAsStringSync();
      expect(
        xml,
        contains('<LinearLayout android:id="@+id/widget_chip_bg"'),
        reason: name,
      );
      expect(
        xml,
        contains('android:background="@drawable/widget_'),
        reason: name,
      );
    }
    final kotlin = File('tool/android_assets/kotlin/KhatwaWidgets.kt')
        .readAsStringSync();
    expect(kotlin, contains('private fun tintBackground('));
    expect(kotlin, contains('"setBackgroundTintList"'));
    expect(kotlin, contains('ColorStateList.valueOf(color)'));
    expect(kotlin, contains('Build.VERSION_CODES.S'));
  });

  test(
    'native inner content scales in dp, independent of system font scale',
    () {
      final kotlin = File('tool/android_assets/kotlin/KhatwaWidgets.kt')
          .readAsStringSync();
      // Per-instance factor parsed from the gallery config and clamped.
      expect(kotlin, contains('config.opt("contentScale")'));
      expect(kotlin, contains('CONTENT_SCALE_MIN = 0.7f'));
      expect(kotlin, contains('CONTENT_SCALE_MAX = 1.6f'));
      // Text sizes use density-independent units, never SP / fontScale.
      expect(kotlin, contains('TypedValue.COMPLEX_UNIT_DIP'));
      expect(kotlin, isNot(contains('TypedValue.COMPLEX_UNIT_SP')));
      expect(kotlin, isNot(contains('fontDivisor')));
      expect(kotlin, isNot(contains('configuration.fontScale')));
      // Padding scales; the two circles' ring is part of the frame and never
      // takes the content scale, while the day-arc marks still follow it.
      expect(kotlin, contains('private fun setPaddingDp('));
      expect(kotlin, isNot(contains('strokeScale')));
      expect(
        RegExp(r'ringBitmap\(theme\.ring, state\.progress, side\)')
            .allMatches(kotlin)
            .length,
        2,
      );
      expect(
        kotlin,
        isNot(
          contains('ringBitmap(theme.ring, state.progress, side, effective)'),
        ),
      );
      expect(kotlin, contains('arcBitmap(context, theme, state, effective)'));
      final preview = File(
        'lib/features/prayer/presentation/widget_preview.dart',
      ).readAsStringSync();
      expect(preview, isNot(contains('strokeScale')));
      expect(preview, contains('The ring belongs to the frame'));
      final gallery = File(
        'lib/features/prayer/presentation/widgets_gallery.dart',
      ).readAsStringSync();
      expect(gallery, isNot(contains('SnackBar(')));
      expect(gallery, contains('KhatwaToast.show('));
      // The background bitmap cache still keys on family/background/size only,
      // so a countdown tick or content-scale change never repaints it.
      expect(
        kotlin,
        contains(
          r'val key = "$family|$background|${wDp.toInt()}x${hDp.toInt()}"',
        ),
      );
      for (final name in <String>[
        'circular',
        'glass_bar',
        'grid',
        'grid_image',
        'arc',
        'list',
        'minimal',
        'time_date',
      ]) {
        final xml = File('tool/android_assets/res/layout/widget_$name.xml')
            .readAsStringSync();
        if (name == 'circular' || name == 'time_date') continue;
        expect(xml, contains('android:id="@+id/widget_content"'), reason: name);
        if (name == 'list') {
          expect(xml, contains('widget_row_content_fajr'));
          expect(xml, contains('widget_iqama_content_isha'));
        }
      }
    },
  );

  test(
    'native backgrounds accept every material and keep their default ink',
    () {
      final kotlin = File('tool/android_assets/kotlin/KhatwaWidgets.kt')
          .readAsStringSync();
      for (final key in <String>[
        'transparent',
        'glass',
        'dark',
        'light',
        'liquid',
        'night',
        'golden',
        'mist',
        'waves',
      ]) {
        expect(
          kotlin.contains('"$key"'),
          isTrue,
          reason: 'native must accept the $key background',
        );
      }
      expect(kotlin, contains('background == "light" || background == "mist"'));
      expect(kotlin, contains('background == "golden"'));
    },
  );

  test(
    'single tap shows the basic refresh toast and double tap cancels it',
    () {
      final kotlin = File('tool/android_assets/kotlin/KhatwaWidgets.kt')
          .readAsStringSync();
      expect(kotlin, contains('REFRESH_TOAST = "جاري التحديث"'));
      expect(kotlin, contains('Toast.makeText('));
      expect(kotlin, contains('mainHandler.removeCallbacksAndMessages(key)'));
      expect(kotlin, contains('mainHandler.postAtTime('));
    },
  );
}
