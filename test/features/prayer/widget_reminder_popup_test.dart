import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/presentation/prayer_screen.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the widget reminder appears as a centred pop-up, not in-list', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    const channel = MethodChannel('khatwa/prayer_device');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'widgetInstances') return <Object?>[];
          if (call.method == 'hijriLabel') return null;
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = PrayerController(
      timeZoneChanges: const Stream<void>.empty(),
    );
    await controller.init();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PrayerScreen(controller: controller),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final reminder = find.byKey(const ValueKey('widget_reminder'));
    expect(reminder, findsOneWidget);
    expect(find.byType(KhatwaDialogCard), findsOneWidget);
    expect(
      find.ancestor(of: reminder, matching: find.byType(KhatwaDialogCard)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(ListView), matching: reminder),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('widget_reminder_add')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('widget_reminder_dismiss')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('widget_reminder_dismiss')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(KhatwaDialogCard), findsNothing);
  });
}
