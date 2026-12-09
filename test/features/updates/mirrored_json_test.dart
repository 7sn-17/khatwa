import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/features/updates/data/mirrored_json.dart';
import 'package:khatwa/features/updates/data/update_mirrors.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';

/// The silent multi-tier fallback: what the user must never notice, and the one
/// error they may see only when *every* mirror is exhausted.
void main() {
  /// A fetcher with no real waiting, so retries are instant under test.
  MirroredJsonFetcher fetcher(http.Client client, {int attempts = 2}) =>
      MirroredJsonFetcher(
        client,
        delay: (_) async {},
        attemptsPerTier: attempts,
      );

  MirrorTier tier(String name, String url) =>
      MirrorTier(name: name, uri: Uri.parse(url));

  final tiers = <MirrorTier>[
    tier('github', 'https://github.com/x/one.json'),
    tier('jsdelivr', 'https://cdn.jsdelivr.net/x/two.json'),
    tier('raw', 'https://raw.githubusercontent.com/x/three.json'),
    tier('supabase', 'https://db.supabase.co/x/four.json'),
  ];

  final document = jsonEncode(<String, dynamic>{
    'patches': <String, dynamic>{},
  });

  test('a dead first tier is invisible: the second one answers', () async {
    final visited = <String>[];
    final client = MockClient((request) async {
      visited.add(request.url.host);
      if (request.url.host == 'github.com') {
        return http.Response('boom', 500);
      }
      return http.Response(document, 200);
    });

    final hit = await fetcher(client).fetch(tiers);

    expect(hit, isNotNull);
    expect(hit!.tier, 'jsdelivr');
    expect(hit.document['patches'], isNotNull);
    // The third and fourth mirrors were never touched.
    expect(visited, <String>['github.com', 'cdn.jsdelivr.net']);
  });

  test(
    'a timeout on one tier and a socket error on the next still succeed',
    () async {
      final client = MockClient((request) async {
        switch (request.url.host) {
          case 'github.com':
            throw TimeoutException('slow');
          case 'cdn.jsdelivr.net':
            throw const SocketException('unreachable');
          default:
            return http.Response(document, 200);
        }
      });

      final hit = await fetcher(client).fetch(tiers);

      expect(hit?.tier, 'raw');
    },
  );

  test('retries a transport failure inside a tier before moving on', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (calls == 1) throw const SocketException('flaky');
      return http.Response(document, 200);
    });

    final hit = await fetcher(client).fetch(tiers);

    expect(hit?.tier, 'github');
    expect(calls, 2);
  });

  test('an HTTP error is not retried, it moves to the next tier', () async {
    final counts = <String, int>{};
    final client = MockClient((request) async {
      final host = request.url.host;
      counts[host] = (counts[host] ?? 0) + 1;
      return http.Response('nope', 403);
    });

    await expectLater(
      fetcher(client).fetch(tiers),
      throwsA(isA<UpdateFailure>()),
    );

    expect(counts.values, everyElement(1));
  });

  test('one honest error when every mirror fails with an HTTP error', () async {
    final client = MockClient((request) async {
      return http.Response('unavailable', 503);
    });

    await expectLater(
      fetcher(client).fetch(tiers),
      throwsA(
        isA<UpdateFailure>().having(
          (failure) => failure.kind,
          'kind',
          UpdateFailureKind.server,
        ),
      ),
    );
  });

  test('one honest error when nothing can be reached at all', () async {
    final client = MockClient((request) async {
      throw const SocketException('no route to host');
    });

    await expectLater(
      fetcher(client).fetch(tiers),
      throwsA(
        isA<UpdateFailure>().having(
          (failure) => failure.kind,
          'kind',
          UpdateFailureKind.offline,
        ),
      ),
    );
  });

  test('one honest error when every mirror runs out of time', () async {
    final client = MockClient((request) async {
      throw TimeoutException('slow');
    });

    await expectLater(
      fetcher(client).fetch(tiers),
      throwsA(
        isA<UpdateFailure>().having(
          (failure) => failure.kind,
          'kind',
          UpdateFailureKind.timeout,
        ),
      ),
    );
  });

  test('404 everywhere means "nothing published", not an error', () async {
    final client = MockClient((request) async => http.Response('', 404));

    expect(await fetcher(client).fetch(tiers), isNull);
  });

  test('a 404 from any mirror means "nothing published"', () async {
    // GitHub says the asset does not exist; the other mirrors are unreachable.
    // That is still "no update", never an error.
    final client = MockClient((request) async {
      if (request.url.host == 'github.com') {
        return http.Response('', 404);
      }
      throw const SocketException('unreachable');
    });

    expect(await fetcher(client).fetch(tiers), isNull);
  });

  test(
    'a malformed document is skipped, and the next mirror is used',
    () async {
      final client = MockClient((request) async {
        if (request.url.host == 'github.com') {
          return http.Response(jsonEncode(<int>[1, 2, 3]), 200);
        }
        return http.Response(document, 200);
      });

      final hit = await fetcher(client).fetch(tiers);

      expect(hit?.tier, 'jsdelivr');
    },
  );

  test('a Supabase row is unwrapped into the document itself', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'db.supabase.co');
      expect(request.url.queryParameters['kind'], 'eq.patch');
      expect(request.headers['apikey'], 'anon-key');
      return http.Response(
        jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{'payload': jsonDecode(document)},
        ]),
        200,
      );
    });

    final realTiers = const UpdateMirrors(
      supabaseUrl: 'https://db.supabase.co/',
      supabaseAnonKey: 'anon-key',
    ).forPatchDocument();

    final hit = await fetcher(client).fetch(realTiers);

    expect(hit?.tier, 'supabase');
    expect(hit?.document['patches'], isNotNull);
  });

  test('the mirror order and URLs are the documented four', () {
    final built = const UpdateMirrors(
      supabaseUrl: 'https://db.supabase.co',
      supabaseAnonKey: 'k',
    ).forUpdateDocument();

    expect(built.map((tier) => tier.name), <String>[
      'github',
      'jsdelivr',
      'raw',
      'supabase',
    ]);
    expect(
      built[0].uri.toString(),
      'https://github.com/7sn-17/khatwa/releases/latest/download/update.json',
    );
    expect(
      built[1].uri.toString(),
      'https://cdn.jsdelivr.net/gh/7sn-17/khatwa@main/updates/update.json',
    );
    expect(
      built[2].uri.toString(),
      'https://raw.githubusercontent.com/7sn-17/khatwa/main/updates/'
      'update.json',
    );
    expect(built[3].uri.host, 'db.supabase.co');
  });

  test(
    'without Supabase configuration only the three GitHub mirrors remain',
    () {
      expect(
        const UpdateMirrors().forPatchDocument().map((tier) => tier.name),
        <String>['github', 'jsdelivr', 'raw'],
      );
    },
  );
}
