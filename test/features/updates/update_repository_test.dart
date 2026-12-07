import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/features/updates/data/update_repository.dart';

void main() {
  test('304 Not Modified is a successful empty check', () async {
    final client = MockClient((request) async {
      expect(request.headers['If-None-Match'], 'abc');
      return http.Response('', 304, headers: {'etag': 'abc'});
    });

    final result = await UpdateRepository(client).check(etag: 'abc');

    expect(result.notModified, isTrue);
    expect(result.check, isNull);
  });

  test('reads update.json from the newest release', () async {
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
                {
                  'name': 'update.json',
                  'browser_download_url': 'https://e/update.json',
                },
              ],
            },
          ]),
          200,
          headers: {'etag': 'xyz'},
        );
      }
      if (request.url.path == '/update.json') {
        return http.Response(
          jsonEncode({
            'versionName': '0.2.0',
            'versionCode': 9,
            'apkUrl': 'https://e/Khatwa.apk',
            'notes': 'notes',
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final result = await UpdateRepository(client).check();

    expect(result.etag, 'xyz');
    expect(result.check, isNotNull);
    expect(result.check!.manifest.versionName, '0.2.0');
    expect(result.check!.manifest.versionCode, 9);
  });

  test('falls back to the Atom feed when the API is rate limited', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        return http.Response('rate limited', 403);
      }
      if (request.url.host == 'github.com') {
        return http.Response(
          '<feed><entry><title>v0.4.0</title>'
          '<link rel="alternate" type="text/html" '
          'href="https://github.com/7sn-17/khatwa/releases/tag/v0.4.0"/>'
          '<updated>2026-12-07T00:00:00Z</updated></entry></feed>',
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final result = await UpdateRepository(client).check();

    expect(result.check?.manifest.versionName, '0.4.0');
    expect(
      result.check?.manifest.apkUrl,
      contains('/releases/download/v0.4.0/Khatwa.apk'),
    );
  });
}
