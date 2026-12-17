import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/features/updates/data/update_mirrors.dart';
import 'package:khatwa/features/updates/data/update_repository.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';

void main() {
  UpdateRepository repository(http.Client client) =>
      UpdateRepository(client, delay: (_) async {});

  /// A UTF-8 JSON response. `http.Response(body, …)` encodes the body as
  /// Latin-1, which throws on the Arabic notes a real catalog carries.
  http.Response jsonResponse(String body) => http.Response.bytes(
    utf8.encode(body),
    200,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );

  final manifest = jsonEncode(<String, dynamic>{
    'versionName': '0.8.0',
    'versionCode': 22,
    'apkUrl':
        'https://github.com/7sn-17/khatwa/releases/download/v0.8.0/Khatwa.apk',
    'notes': 'ملاحظات',
  });

  test('reads update.json from the primary mirror', () async {
    final client = MockClient((request) async {
      expect(request.url.path, contains('update.json'));
      expect(request.url.host, 'github.com');
      return jsonResponse(manifest);
    });

    final result = await repository(client).check();

    expect(result.hasRelease, isTrue);
    expect(result.check!.manifest.versionName, '0.8.0');
    expect(result.check!.manifest.versionCode, 22);
    expect(result.check!.source, UpdateSource.github);
  });

  test('falls back to the CDN mirror when the release asset fails', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'github.com') {
        return http.Response('rate limited', 403);
      }
      if (request.url.host == 'cdn.jsdelivr.net') {
        return jsonResponse(manifest);
      }
      return http.Response('', 404);
    });

    final result = await repository(client).check();

    expect(result.check!.source, UpdateSource.jsdelivr);
    expect(result.check!.manifest.versionName, '0.8.0');
  });

  test('nothing published anywhere is a success, not an error', () async {
    final client = MockClient((request) async => http.Response('', 404));

    final result = await repository(client).check();

    expect(result.hasRelease, isFalse);
  });

  test('every mirror failing is the one surfaced failure', () async {
    final client = MockClient((request) async => http.Response('down', 503));

    await expectLater(
      repository(client).check(),
      throwsA(
        isA<UpdateFailure>().having(
          (failure) => failure.kind,
          'kind',
          UpdateFailureKind.server,
        ),
      ),
    );
  });

  test('an insecure APK url is refused', () async {
    final client = MockClient(
      (request) async => http.Response(
        jsonEncode(<String, String>{
          'versionName': '0.8.0',
          'apkUrl': 'http://insecure/Khatwa.apk',
        }),
        200,
      ),
    );

    await expectLater(
      repository(client).check(),
      throwsA(
        isA<UpdateFailure>().having(
          (failure) => failure.kind,
          'kind',
          UpdateFailureKind.malformed,
        ),
      ),
    );
  });

  test('the repository targets the committed mirror directory', () {
    const mirrors = UpdateMirrors();
    expect(UpdateMirrors.directory, 'updates');
    // Every free mirror reads the copy committed at `updates/`; the release
    // asset is the authority behind them.
    final committed = mirrors
        .forUpdateDocument()
        .where((tier) => tier.name != 'github')
        .map((tier) => tier.uri.path);
    expect(committed, everyElement(endsWith('/updates/update.json')));
    expect(
      mirrors.forUpdateDocument()[2].uri.path,
      '/7sn-17/khatwa/main/updates/update.json',
    );
  });
}
