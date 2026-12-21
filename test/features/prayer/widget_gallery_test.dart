import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<MethodCall>> pumpGallery(
    WidgetTester tester,
    PrayerController c, {
    List<Object?> instances = const [],
    double textScale = 1,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('khatwa/prayer_device');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'widgetInstances') return instances;
          return true;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
        home: PrayerTheme(child: PrayerWidgetGalleryScreen(controller: c)),
      ),
    );
    await tester.pumpAndSettle();
    return calls;
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 12 && finder.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -320));
      await tester.pumpAndSettle();
    }
    expect(finder, findsWidgets);
    await tester.ensureVisible(finder.first);
    await tester.pumpAndSettle();
  }

  PrayerWidgetPreview livePreview(WidgetTester tester) => tester
      .widget<PrayerWidgetPreview>(find.byType(PrayerWidgetPreview).first);

  testWidgets('step 1 is a visual grid of the eight designs, no toggles', (
    tester,
  ) async {
    final c = PrayerController();
    await c.init();
    await pumpGallery(tester, c);
    expect(find.text('أدوات الصلاة'), findsOneWidget);
    // Eight true previews, one per design card (the grid builds lazily, so
    // count the cards by scrolling through them).
    final seen = <String>{};
    for (var i = 0; i < 8; i++) {
      for (final family in PrayerWidgetFamily.values) {
        if (find
            .byKey(ValueKey('widget_family_${family.key}'))
            .evaluate()
            .isNotEmpty) {
          seen.add(family.key);
        }
      }
      await tester.drag(find.byType(ListView), const Offset(0, -320));
      await tester.pumpAndSettle();
    }
    expect(seen.length, 8);
    expect(seen, isNot(contains('date')));
    expect(seen, contains('timeDate'));
    expect(find.byType(PrayerWidgetPreview), findsWidgets);
    // The useless light/dark preview toggles are gone.
    expect(find.byKey(const ValueKey('preview_wallpaper_dark')), findsNothing);
    expect(find.byKey(const ValueKey('preview_wallpaper_light')), findsNothing);
    c.dispose();
  });

  testWidgets('placed widget customises alone; colours save per widget', (
    tester,
  ) async {
    final c = PrayerController();
    await c.init();
    final calls = await pumpGallery(
      tester,
      c,
      instances: <Object?>[
        <String, Object?>{
          'id': 42,
          'family': 'minimal',
          'config': jsonEncode(<String, Object?>{
            'family': 'minimal',
            'ringColor': 0xFFFFFFFF,
            'nameColor': 0xFFFFFFFF,
          }),
        },
      ],
    );
    await tester.tap(find.byKey(const ValueKey('widget_instance_42')));
    await tester.pumpAndSettle();
    expect(livePreview(tester).config.family, PrayerWidgetFamily.minimal);
    expect(livePreview(tester).config.nameColor, 0xFFFFFFFF);

    // Palettes are not all open: expand the name row, then pick black
    // (palette index 1).
    expect(find.byKey(const ValueKey('name_color_1')), findsNothing);
    await scrollTo(tester, find.byKey(const ValueKey('element_row_name')));
    await tester.tap(find.byKey(const ValueKey('element_row_name')));
    await tester.pumpAndSettle();
    final blackDot = find.byKey(const ValueKey('name_color_1'));
    await scrollTo(tester, blackDot);
    await tester.tap(blackDot);
    await tester.pumpAndSettle();

    // Back to the live preview: only the name changed.
    for (
      var i = 0;
      i < 12 && find.byType(PrayerWidgetPreview).evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
    }
    final preview = livePreview(tester);
    expect(preview.config.nameColor, 0xFF000000);
    expect(preview.config.ringColor, 0xFFFFFFFF);
    expect(preview.config.timeColor, 0xFFFFFFFF);
    // Applying a colour on a placed widget updates it immediately.
    final live = calls.where((call) => call.method == 'setWidgetConfig');
    expect(live, isNotEmpty);
    expect((live.last.arguments as Map)['widgetId'], 42);
    final liveConfig = PrayerWidgetConfig.fromJson(
      Map<String, dynamic>.from(
        jsonDecode((live.last.arguments as Map)['config'] as String) as Map,
      ),
    );
    expect(liveConfig.nameColor, 0xFF000000);

    // Background applies to the same instance immediately too.
    await scrollTo(tester, find.byKey(const ValueKey('background_glass')));
    await tester.tap(find.byKey(const ValueKey('background_glass')));
    await tester.pumpAndSettle();
    final afterBg = calls
        .where((call) => call.method == 'setWidgetConfig')
        .last;
    expect(
      PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(
          jsonDecode((afterBg.arguments as Map)['config'] as String) as Map,
        ),
      ).background,
      PrayerWidgetBackground.glass,
    );

    await scrollTo(tester, find.byKey(const ValueKey('pin_widget_button')));
    expect(find.text('حفظ التغييرات'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pin_widget_button')));
    await tester.pumpAndSettle();
    final saved = calls.where((call) => call.method == 'setWidgetConfig');
    expect(saved.length, greaterThanOrEqualTo(2));
    final savedConfig = PrayerWidgetConfig.fromJson(
      Map<String, dynamic>.from(
        jsonDecode((saved.last.arguments as Map)['config'] as String) as Map,
      ),
    );
    expect(savedConfig.nameColor, 0xFF000000);
    expect(savedConfig.background, PrayerWidgetBackground.glass);
    expect(savedConfig.showIqama, isTrue);
    c.dispose();
  });

  testWidgets(
    'content size slider and steps scale preview and save per instance',
    (tester) async {
      final c = PrayerController();
      await c.init();
      final calls = await pumpGallery(
        tester,
        c,
        instances: <Object?>[
          <String, Object?>{
            'id': 42,
            'family': 'minimal',
            // An old config with no contentScale: must start at 100%.
            'config': jsonEncode(<String, Object?>{
              'family': 'minimal',
              'ringColor': 0xFFFFFFFF,
            }),
          },
          <String, Object?>{
            'id': 77,
            'family': 'circular',
            'config': jsonEncode(
              PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.circular)
                  .copyWith(contentScale: 1.3)
                  .toJson(),
            ),
          },
        ],
      );
      await tester.tap(find.byKey(const ValueKey('widget_instance_42')));
      await tester.pumpAndSettle();
      expect(livePreview(tester).config.contentScale, 1.0);
      expect(find.text('حجم المحتوى'), findsWidgets);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('content_scale_percent')))
            .data,
        '100%',
      );

      // Quick +10% step updates the live preview and saves this instance only.
      await scrollTo(
        tester,
        find.byKey(const ValueKey('content_scale_step_up')),
      );
      await tester.tap(find.byKey(const ValueKey('content_scale_step_up')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('content_scale_percent')))
            .data,
        '110%',
      );
      final afterStep = calls.where((call) => call.method == 'setWidgetConfig');
      expect(afterStep, isNotEmpty);
      expect((afterStep.last.arguments as Map)['widgetId'], 42);
      final stepped = PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(
          jsonDecode((afterStep.last.arguments as Map)['config'] as String)
              as Map,
        ),
      );
      expect(stepped.contentScale, 1.1);

      Future<void> backToPreview() async {
        for (
          var i = 0;
          i < 12 && find.byType(PrayerWidgetPreview).evaluate().isEmpty;
          i++
        ) {
          await tester.drag(find.byType(ListView), const Offset(0, 350));
          await tester.pumpAndSettle();
        }
        expect(find.byType(PrayerWidgetPreview), findsWidgets);
      }

      await backToPreview();
      expect(livePreview(tester).config.contentScale, 1.1);
      await scrollTo(
        tester,
        find.byKey(const ValueKey('content_scale_slider')),
      );

      // The slider drives the same config live and commits on release.
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('content_scale_slider')),
      );
      slider.onChanged!(130);
      slider.onChangeEnd!(130);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('content_scale_percent')))
            .data,
        '130%',
      );
      final afterSlider = calls
          .where((call) => call.method == 'setWidgetConfig')
          .last;
      expect((afterSlider.arguments as Map)['widgetId'], 42);
      final slid = PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(
          jsonDecode((afterSlider.arguments as Map)['config'] as String) as Map,
        ),
      );
      expect(slid.contentScale, 1.3);
      await backToPreview();
      expect(livePreview(tester).config.contentScale, 1.3);
      await scrollTo(tester, find.byKey(const ValueKey('content_scale_reset')));

      // Reset returns to 100% and disables itself at the default.
      await tester.tap(find.byKey(const ValueKey('content_scale_reset')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('content_scale_percent')))
            .data,
        '100%',
      );
      final reset = calls
          .where((call) => call.method == 'setWidgetConfig')
          .last;
      expect(
        PrayerWidgetConfig.fromJson(
          Map<String, dynamic>.from(
            jsonDecode((reset.arguments as Map)['config'] as String) as Map,
          ),
        ).contentScale,
        1.0,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('content_scale_reset')),
            )
            .onPressed,
        isNull,
      );
      await backToPreview();
      expect(livePreview(tester).config.contentScale, 1.0);
      await scrollTo(tester, find.byKey(const ValueKey('content_scale_reset')));

      // Every save touched widget 42; the other instance kept its own 130%.
      expect(
        calls
            .where((call) => call.method == 'setWidgetConfig')
            .every((call) => (call.arguments as Map)['widgetId'] == 42),
        isTrue,
      );
      await tester.tap(find.byIcon(LucideIcons.arrowRight));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('widget_instance_77')));
      await tester.pumpAndSettle();
      expect(livePreview(tester).config.contentScale, 1.3);
      expect(find.textContaining('الحلقة نفسها لا تتغيّر'), findsOneWidget);
      c.dispose();
    },
  );

  testWidgets('new design: backgrounds, base colour, iqama, no size pickers', (
    tester,
  ) async {
    final c = PrayerController();
    await c.init();
    final calls = await pumpGallery(tester, c);

    final gridCard = find.byKey(const ValueKey('widget_family_grid'));
    await scrollTo(tester, gridCard);
    await tester.tap(gridCard);
    await tester.pumpAndSettle();
    expect(find.text('شبكة اليوم'), findsWidgets);
    // No size picker; every background is offered with dark preserved as
    // this family's default.
    expect(find.byKey(const ValueKey('widget_size_small')), findsNothing);
    expect(find.byKey(const ValueKey('widget_size_large')), findsNothing);
    expect(livePreview(tester).config.background, PrayerWidgetBackground.dark);
    await scrollTo(tester, find.byKey(const ValueKey('background_light')));
    await tester.tap(find.byKey(const ValueKey('background_light')));
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 12 && find.byType(PrayerWidgetPreview).evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
    }
    expect(livePreview(tester).config.background, PrayerWidgetBackground.light);
    expect(
      livePreview(tester).config.elementColors.every((c) => c == 0xFF000000),
      isTrue,
    );
    await scrollTo(tester, find.byKey(const ValueKey('background_glass')));
    await tester.tap(find.byKey(const ValueKey('background_glass')));
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 12 && find.byType(PrayerWidgetPreview).evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
    }
    expect(
      livePreview(tester).config.elementColors.every((c) => c == 0xFFFFFFFF),
      isTrue,
    );

    // Base colour emerald (index 2) sets every element at once.
    await scrollTo(tester, find.byKey(const ValueKey('base_color_2')));
    await tester.tap(find.byKey(const ValueKey('base_color_2')));
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 12 && find.byType(PrayerWidgetPreview).evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
    }
    expect(
      livePreview(tester).config.elementColors.every((c) => c == 0xFF0E5A4F),
      isTrue,
    );

    // Iqama toggle off, then pin: the config travels with the request.
    await scrollTo(tester, find.byKey(const ValueKey('widget_show_iqama')));
    await tester.tap(find.byKey(const ValueKey('widget_show_iqama')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('pin_widget_button')));
    expect(find.text('حفظ وإضافة إلى الشاشة'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pin_widget_button')));
    await tester.pumpAndSettle();
    final pin = calls.where((call) => call.method == 'requestPinWidget');
    expect(pin.length, 1);
    final pinArgs = pin.first.arguments as Map;
    expect(pinArgs['family'], 'grid');
    expect(pinArgs.containsKey('size'), isFalse);
    final pinnedConfig = PrayerWidgetConfig.fromJson(
      Map<String, dynamic>.from(jsonDecode(pinArgs['config'] as String) as Map),
    );
    expect(pinnedConfig.showIqama, isFalse);
    expect(pinnedConfig.ringColor, 0xFF0E5A4F);
    expect(pinnedConfig.background, PrayerWidgetBackground.glass);
    c.dispose();
  });

  testWidgets('colour wheel picks a custom colour and saves it', (
    tester,
  ) async {
    final c = PrayerController();
    await c.init();
    final calls = await pumpGallery(
      tester,
      c,
      instances: <Object?>[
        <String, Object?>{
          'id': 55,
          'family': 'grid',
          'config': jsonEncode(
            PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.grid).toJson(),
          ),
        },
      ],
    );
    await tester.tap(find.byKey(const ValueKey('widget_instance_55')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('element_row_name')));
    await tester.tap(find.byKey(const ValueKey('element_row_name')));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('name_color_wheel')));
    await tester.tap(find.byKey(const ValueKey('name_color_wheel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('color_wheel_picker')), findsOneWidget);
    final wheel = find.byKey(const ValueKey('color_wheel_picker'));
    final centre = tester.getCenter(wheel);
    final gesture = await tester.startGesture(centre);
    await gesture.moveBy(const Offset(55, -20));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    final done = find.byKey(const ValueKey('color_picker_done'));
    await tester.ensureVisible(done);
    await tester.tap(done);
    await tester.pumpAndSettle();
    final saved = calls.where((call) => call.method == 'setWidgetConfig');
    expect(saved, isNotEmpty);
    final savedConfig = PrayerWidgetConfig.fromJson(
      Map<String, dynamic>.from(
        jsonDecode((saved.last.arguments as Map)['config'] as String) as Map,
      ),
    );
    expect(savedConfig.nameColor, isNot(0xFFFFFFFF));
    expect(savedConfig.nameColor, isNot(0xFF000000));
    c.dispose();
  });

  testWidgets('every material background saves per placed instance', (
    tester,
  ) async {
    final c = PrayerController();
    await c.init();
    final calls = await pumpGallery(
      tester,
      c,
      instances: <Object?>[
        <String, Object?>{
          'id': 77,
          'family': 'grid',
          'config': jsonEncode(
            PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.grid).toJson(),
          ),
        },
      ],
    );
    await tester.tap(find.byKey(const ValueKey('widget_instance_77')));
    await tester.pumpAndSettle();
    for (final background in kPrayerWidgetBackgrounds) {
      await scrollTo(
        tester,
        find.byKey(ValueKey('background_${background.key}')),
      );
      await tester.tap(find.byKey(ValueKey('background_${background.key}')));
      await tester.pumpAndSettle();
      final saved = calls.where((call) => call.method == 'setWidgetConfig');
      expect(saved, isNotEmpty, reason: background.key);
      final args = saved.last.arguments as Map;
      expect(args['widgetId'], 77);
      final config = PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(jsonDecode(args['config'] as String) as Map),
      );
      expect(config.background, background);
    }
    c.dispose();
  });

  testWidgets('gallery and customisation survive a large system font', (
    tester,
  ) async {
    final c = PrayerController();
    await c.init();
    await pumpGallery(tester, c, textScale: 1.6);
    expect(tester.takeException(), isNull);
    final card = find.byKey(const ValueKey('widget_family_circular'));
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await scrollTo(tester, find.byKey(const ValueKey('background_liquid')));
    expect(find.byKey(const ValueKey('widget_size_small')), findsNothing);
    await scrollTo(tester, find.byKey(const ValueKey('pin_widget_button')));
    expect(tester.takeException(), isNull);
    c.dispose();
  });
}
