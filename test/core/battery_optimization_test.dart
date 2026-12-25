import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/media/battery_optimization.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('khatwa/prayer_device');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'reads the OS battery-exemption answer through the device channel',
    () async {
      var asked = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'isIgnoringBatteryOptimizations');
            asked++;
            return true;
          });

      expect(await BatteryOptimization.isIgnoring(), isTrue);
      expect(asked, 1);
    },
  );

  test(
    'a missing channel fails soft to false, keeping the prompt visible',
    () async {
      expect(await BatteryOptimization.isIgnoring(), isFalse);
    },
  );
}
