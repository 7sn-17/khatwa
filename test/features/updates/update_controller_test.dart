import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/application/update_state.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a manual check surfaces an available update', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();

    final client = MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        return http.Response(
          jsonEncode([
            {
              'tag_name': 'v0.2.0',
              'draft': false,
              'html_url': 'https://e/tag',
              'assets': [
                {
                  'name': 'Khatwa.apk',
                  'browser_download_url': 'https://e/Khatwa.apk',
                },
              ],
            },
          ]),
          200,
          headers: {'etag': 'e1'},
        );
      }
      return http.Response('not found', 404);
    });

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        installedVersionProvider.overrideWith(
          (ref) async => AppVersion.tryParse('0.1.0+1')!,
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

    await container.read(updateControllerProvider.notifier).check(force: true);

    final state = container.read(updateControllerProvider);
    expect(state.status, UpdateStatus.available);
    expect(state.manifest?.versionName, '0.2.0');
    expect(preferences.getString('update_etag'), 'e1');
  });
}
