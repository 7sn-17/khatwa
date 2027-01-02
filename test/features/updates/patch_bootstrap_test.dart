import 'package:flutter/services.dart';
import 'package:flutter_patcher/flutter_patcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/application/patch_bootstrap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('crash protection tolerates more than one failed start', () {
    expect(PatchBootstrap.maxCrashCount, greaterThan(1));
    expect(
      PatchBootstrap.verifyAfter,
      lessThanOrEqualTo(const Duration(seconds: 5)),
    );
  });

  test(
    'initialize sends the raised crash threshold to flutter_patcher',
    () async {
      FlutterPatcher.debugAssumeSupported = true;
      addTearDown(() {
        FlutterPatcher.debugAssumeSupported = false;
      });
      final calls = <MethodCall>[];
      const channel = MethodChannel('flutter_patcher');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await PatchBootstrap.initialize();

      final save = calls.firstWhere((call) => call.method == 'saveConfig');
      final args = Map<Object?, Object?>.from(save.arguments as Map);
      expect(args['maxCrashCount'], PatchBootstrap.maxCrashCount);
      expect(args['maxCrashCount'], 3);
    },
  );
}
