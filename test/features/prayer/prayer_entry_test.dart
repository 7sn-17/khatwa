import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:material_ui/material_ui.dart';

class _RecordingScheduler extends InMemoryAdhanScheduler {
  final List<String> calls = <String>[];

  @override
  Future<bool> notificationsPermitted() async {
    calls.add('notificationsPermitted');
    return false;
  }

  @override
  Future<bool> exactAlarmPermitted() async {
    calls.add('exactAlarmPermitted');
    return false;
  }
}

class _SlowActivateController extends PrayerController {
  @override
  Future<void> activate() => Completer<void>().future;
}

class _RecordingLocation extends InMemoryLocationService {
  final List<String> calls = <String>[];

  @override
  Future<bool> hasPermission() async {
    calls.add('hasPermission');
    return false;
  }

  @override
  Future<bool> requestPermission() async {
    calls.add('requestPermission');
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the prayer screen opens while native activation is slow', () async {
    final controller = _SlowActivateController();
    final container = ProviderContainer(
      overrides: [prayerControllerProvider.overrideWithValue(controller)],
    );
    addTearDown(container.dispose);
    final ready = await container
        .read(prayerReadyProvider.future)
        .timeout(const Duration(seconds: 2));
    expect(identical(ready, controller), isTrue);
    controller.dispose();
  });

  testWidgets('first entry asks for location first, then shows permissions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final location = _RecordingLocation();
    final scheduler = _RecordingScheduler();
    final store = InMemoryPrayerStore();
    final controller = PrayerController(
      store: store,
      scheduler: scheduler,
      location: location,
    );
    await controller.init();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prayerReadyProvider.overrideWith((ref) async => controller),
        ],
        child: ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, _) => MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) =>
                Directionality(textDirection: TextDirection.rtl, child: child!),
            home: const PrayerEntryScreen(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(location.calls.take(2), ['hasPermission', 'requestPermission']);
    expect(find.text('أذونات مواقيت الصلاة'), findsOneWidget);
    expect(find.text('الموقع'), findsOneWidget);
    expect(find.text('الإشعارات'), findsOneWidget);
    expect(find.text('المنبهات الدقيقة'), findsOneWidget);
    controller.dispose();
  });
}
