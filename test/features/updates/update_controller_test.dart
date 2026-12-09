import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/application/update_state.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final updateJson = jsonEncode(<String, dynamic>{
    'versionName': '0.8.0',
    'versionCode': 22,
    'apkUrl':
        'https://github.com/7sn-17/khatwa/releases/download/v0.8.0/Khatwa.apk',
  });

  Future<ProviderContainer> mount(http.Client client) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        installedVersionProvider.overrideWith(
          (ref) async => AppVersion.tryParse('0.7.0+21')!,
        ),
        updateHttpClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(
      updateControllerProvider,
      (previous, next) {},
    );
    addTearDown(subscription.close);
    return container;
  }

  test('a manual check surfaces an available update', () async {
    final container = await mount(
      MockClient((request) async => http.Response(updateJson, 200)),
    );

    await container.read(updateControllerProvider.notifier).check(force: true);

    final state = container.read(updateControllerProvider);
    expect(state.status, UpdateStatus.available);
    expect(state.manifest?.versionName, '0.8.0');
    expect(state.errorKind, isNull);
  });

  test(
    'a manual check reports one honest error when every mirror fails',
    () async {
      final container = await mount(
        MockClient((request) async => http.Response('down', 503)),
      );

      await container
          .read(updateControllerProvider.notifier)
          .check(force: true);

      final state = container.read(updateControllerProvider);
      expect(state.status, UpdateStatus.failed);
      expect(state.errorKind, UpdateFailureKind.server);
      expect(state.hasUpdate, isFalse);
    },
  );

  test(
    'a background failure stays silent and leaves the cooldown unarmed',
    () async {
      final container = await mount(
        MockClient((request) async => http.Response('down', 503)),
      );

      await container.read(updateControllerProvider.notifier).maybeCheck();

      final state = container.read(updateControllerProvider);
      expect(state.status, UpdateStatus.idle);
      expect(state.errorKind, isNull);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getInt(UpdateController.lastCheckKey), isNull);
    },
  );
}
