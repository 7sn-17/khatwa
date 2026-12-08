import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/patch_engine.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A scripted engine: records installs and returns canned boot reports.
class _FakeEngine implements PatchEngine {
  _FakeEngine({
    this.available = true,
    this.boot = const PatchBootReport(),
    this.applyOk = true,
  });

  final bool available;
  final PatchBootReport boot;
  final bool applyOk;

  String? appliedPath;
  int installs = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<int> acceptedSeq() async => 0;

  @override
  Future<int?> installedSeq() async => null;

  @override
  Future<PatchApplyOutcome> applyFile(String path) async {
    installs++;
    appliedPath = path;
    return PatchApplyOutcome(
      ok: applyOk,
      error: applyOk ? null : 'signatureInvalid',
    );
  }

  @override
  Future<PatchBootReport> lastBoot() async => boot;

  @override
  Future<void> rollback() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final patchBytes = List<int>.generate(512, (i) => i % 256);

  Future<Directory> tempDir() async {
    final dir = await Directory.systemTemp.createTemp('khatwa_patch_test');
    addTearDown(() async {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    return dir;
  }

  String catalogJson({int seq = 900, int base = 18, String? notes}) =>
      jsonEncode(<String, dynamic>{
        'patches': <String, dynamic>{
          '$base': <String, dynamic>{
            'baseVersionCode': base,
            'baseVersionName': '0.6.0',
            'seq': seq,
            'fileName': '$base-arm64-v8a.fptc',
            'url': 'https://example.com/$base-arm64-v8a.fptc',
            'size': patchBytes.length,
            'notes': notes ?? 'إصلاح سريع',
          },
        },
      });

  ProviderContainer containerWith({
    required SharedPreferences prefs,
    required http.Client client,
    required PatchEngine engine,
    required Directory directory,
    String version = '0.6.0+18',
  }) {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        installedVersionProvider.overrideWith(
          (ref) async => AppVersion.tryParse(version)!,
        ),
        updateHttpClientProvider.overrideWithValue(client),
        patchEngineProvider.overrideWithValue(engine),
        patchDirectoryProvider.overrideWith((ref) async => directory),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test(
    'downloads, installs and remembers a patch for the installed build',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await tempDir();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('patch.json')) {
          return http.Response.bytes(
            utf8.encode(catalogJson()),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response.bytes(patchBytes, 200);
      });
      final engine = _FakeEngine();

      final container = containerWith(
        prefs: prefs,
        client: client,
        engine: engine,
        directory: dir,
      );
      final sub = container.listen(patchControllerProvider, (p, n) {});
      addTearDown(sub.close);

      await container.read(patchControllerProvider.notifier).apply();

      final state = container.read(patchControllerProvider);
      expect(state.phase, PatchPhase.pendingRestart);
      expect(state.seq, 900);
      expect(engine.installs, 1);
      expect(engine.appliedPath, isNotNull);
      expect(prefs.getInt(PatchController.pendingSeqKey), 900);
      expect(prefs.getString(PatchController.pendingNotesKey), 'إصلاح سريع');
    },
  );

  test(
    'a rejected install stays soft and never marks the patch ready',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final dir = await tempDir();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('patch.json')) {
          return http.Response.bytes(
            utf8.encode(catalogJson()),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response.bytes(patchBytes, 200);
      });
      final engine = _FakeEngine(applyOk: false);
      final container = containerWith(
        prefs: prefs,
        client: client,
        engine: engine,
        directory: dir,
      );
      final sub = container.listen(patchControllerProvider, (p, n) {});
      addTearDown(sub.close);

      await container.read(patchControllerProvider.notifier).apply();

      final state = container.read(patchControllerProvider);
      expect(state.phase, PatchPhase.failed);
      expect(prefs.getInt(PatchController.pendingSeqKey), isNull);
    },
  );

  test('steps aside when a newer full release is available', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final dir = await tempDir();
    var catalogRequests = 0;
    final client = MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        return http.Response(
          jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'tag_name': 'v0.7.0',
              'draft': false,
              'html_url': 'https://e/tag',
              'assets': <Map<String, Object?>>[
                <String, Object?>{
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
      if (request.url.path.endsWith('patch.json')) {
        catalogRequests++;
        return http.Response('{}', 200);
      }
      return http.Response('not found', 404);
    });
    final engine = _FakeEngine();
    final container = containerWith(
      prefs: prefs,
      client: client,
      engine: engine,
      directory: dir,
    );
    final updateSub = container.listen(updateControllerProvider, (p, n) {});
    addTearDown(updateSub.close);
    final patchSub = container.listen(patchControllerProvider, (p, n) {});
    addTearDown(patchSub.close);

    await container.read(updateControllerProvider.notifier).check(force: true);
    expect(container.read(updateControllerProvider).hasUpdate, isTrue);

    await container.read(patchControllerProvider.notifier).apply();

    expect(container.read(patchControllerProvider).phase, PatchPhase.idle);
    expect(engine.installs, 0);
    expect(catalogRequests, 0, reason: 'must not patch behind a release');
  });

  test('boot announces a running patch once, then never again', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      PatchController.launchedKey: true,
      PatchController.pendingSeqKey: 900,
      PatchController.pendingNotesKey: 'ملاحظات',
    });
    final prefs = await SharedPreferences.getInstance();
    final dir = await tempDir();
    final engine = _FakeEngine(
      boot: const PatchBootReport(status: 'patched', patchSeq: 900),
    );
    final container = containerWith(
      prefs: prefs,
      client: MockClient((request) async => http.Response('', 404)),
      engine: engine,
      directory: dir,
    );
    final sub = container.listen(patchControllerProvider, (p, n) {});
    addTearDown(sub.close);
    final controller = container.read(patchControllerProvider.notifier);

    final first = await controller.boot();
    expect(first, isNotNull);
    expect(first!.seq, 900);
    expect(first.notes, 'ملاحظات');

    final second = await controller.boot();
    expect(second, isNull);
    expect(prefs.getInt(PatchController.announcedSeqKey), 900);
  });

  test('boot forgets a patch that failed to start', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      PatchController.launchedKey: true,
      PatchController.pendingSeqKey: 900,
      PatchController.pendingNotesKey: 'ملاحظات',
    });
    final prefs = await SharedPreferences.getInstance();
    final dir = await tempDir();
    final engine = _FakeEngine(
      boot: const PatchBootReport(
        status: 'droppedCircuitBreaker',
        patchSeq: 900,
        healthy: false,
      ),
    );
    final container = containerWith(
      prefs: prefs,
      client: MockClient((request) async => http.Response('', 404)),
      engine: engine,
      directory: dir,
    );
    final sub = container.listen(patchControllerProvider, (p, n) {});
    addTearDown(sub.close);
    final controller = container.read(patchControllerProvider.notifier);

    expect(await controller.boot(), isNull);
    expect(prefs.getInt(PatchController.pendingSeqKey), isNull);
  });

  test('does nothing when the build cannot take patches', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final dir = await tempDir();
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('{}', 200);
    });
    final engine = _FakeEngine(available: false);
    final container = containerWith(
      prefs: prefs,
      client: client,
      engine: engine,
      directory: dir,
    );
    final sub = container.listen(patchControllerProvider, (p, n) {});
    addTearDown(sub.close);

    await container.read(patchControllerProvider.notifier).apply();

    expect(container.read(patchControllerProvider).supported, isFalse);
    expect(engine.installs, 0);
    expect(requests, 0);
  });
}
