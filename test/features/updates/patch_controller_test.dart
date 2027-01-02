import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/patch_diagnostics.dart';
import 'package:khatwa/features/updates/application/patch_engine.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/domain/android_abi.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A scripted engine: records installs and returns canned boot reports.
class _FakeEngine implements PatchEngine {
  _FakeEngine({
    this.available = true,
    this.boot = const PatchBootReport(),
    this.applyOk = true,
    this.applyError,
    this.rejectBlacklistedUntilCleared = false,
    this.targetInfo = const PatchTargetInfo(),
  });

  final bool available;
  PatchBootReport boot;
  final bool applyOk;
  final String? applyError;
  final bool rejectBlacklistedUntilCleared;
  final PatchTargetInfo targetInfo;

  String? appliedPath;
  int installs = 0;
  int clearBlacklistCalls = 0;
  int rollbackCalls = 0;

  /// How many times the controller asked the engine whether this build can be
  /// patched at all. A 32-bit device must never get this far.
  int availabilityChecks = 0;

  @override
  Future<bool> isAvailable() async {
    availabilityChecks++;
    return available;
  }

  @override
  Future<PatchTargetInfo> target() async => targetInfo;

  @override
  Future<PatchApplyOutcome> applyFile(String path) async {
    installs++;
    appliedPath = path;
    if (rejectBlacklistedUntilCleared && clearBlacklistCalls == 0) {
      return const PatchApplyOutcome(
        ok: false,
        error: 'blacklisted',
        message: 'blacklisted',
      );
    }
    return PatchApplyOutcome(
      ok: applyOk,
      error: applyOk ? null : (applyError ?? 'signatureInvalid'),
    );
  }

  @override
  Future<PatchBootReport> lastBoot() async => boot;

  @override
  Future<void> rollback() async {
    rollbackCalls++;
  }

  @override
  Future<void> clearBlacklist() async {
    clearBlacklistCalls++;
  }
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

  /// A client that serves the catalog and the patch bytes.
  MockClient patchServer({int seq = 900, int catalogStatus = 200}) {
    return MockClient((request) async {
      if (request.url.path.endsWith('patch.json')) {
        return http.Response.bytes(
          utf8.encode(catalogJson(seq: seq)),
          catalogStatus,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response.bytes(patchBytes, 200);
    });
  }

  ProviderContainer containerWith({
    required SharedPreferences prefs,
    required http.Client client,
    required PatchEngine engine,
    required Directory directory,
    String version = '0.6.0+18',
    AndroidAbi abi = AndroidAbi.arm64,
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
        androidAbiProvider.overrideWithValue(abi),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<
    ({
      ProviderContainer container,
      _FakeEngine engine,
      SharedPreferences prefs,
      Directory directory,
    })
  >
  mount({
    int seq = 900,
    int acceptedSeq = 0,
    bool available = true,
    bool applyOk = true,
    String? applyError,
    bool rejectBlacklistedUntilCleared = false,
    PatchBootReport boot = const PatchBootReport(),
    Map<String, Object> prefs = const <String, Object>{},
    http.Client? client,
    AndroidAbi abi = AndroidAbi.arm64,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final sharedPrefs = await SharedPreferences.getInstance();
    final dir = await tempDir();
    final engine = _FakeEngine(
      available: available,
      applyOk: applyOk,
      applyError: applyError,
      rejectBlacklistedUntilCleared: rejectBlacklistedUntilCleared,
      boot: boot,
      targetInfo: PatchTargetInfo(
        strategy: 'so',
        signed: true,
        acceptedSeq: acceptedSeq,
      ),
    );
    final container = containerWith(
      prefs: sharedPrefs,
      client: client ?? patchServer(seq: seq),
      engine: engine,
      directory: dir,
      abi: abi,
    );
    final sub = container.listen(patchControllerProvider, (p, n) {});
    addTearDown(sub.close);
    return (
      container: container,
      engine: engine,
      prefs: sharedPrefs,
      directory: dir,
    );
  }

  test(
    'downloads, installs and remembers a patch for the installed build',
    () async {
      final mounted = await mount();
      await mounted.container.read(patchControllerProvider.notifier).checkNow();

      final state = mounted.container.read(patchControllerProvider);
      expect(state.phase, PatchPhase.pendingRestart);
      expect(state.seq, 900);
      expect(state.supported, isTrue);
      expect(state.strategy, 'so');
      expect(state.installedBuild, 18);
      expect(mounted.engine.installs, 1);
      expect(mounted.engine.appliedPath, isNotNull);
      expect(mounted.prefs.getInt(PatchController.pendingSeqKey), 900);
      expect(
        mounted.prefs.getString(PatchController.pendingNotesKey),
        'إصلاح سريع',
      );
    },
  );

  test(
    'a rejected install stays soft and never marks the patch ready',
    () async {
      final mounted = await mount(applyOk: false);
      await mounted.container.read(patchControllerProvider.notifier).checkNow();

      final state = mounted.container.read(patchControllerProvider);
      expect(state.phase, PatchPhase.failed);
      expect(state.applyResult, 'signatureInvalid');
      expect(mounted.prefs.getInt(PatchController.pendingSeqKey), isNull);
    },
  );

  test('checkNow reports the outcome and fills the diagnostics', () async {
    final mounted = await mount(acceptedSeq: 3);
    final summary = await mounted.container
        .read(patchControllerProvider.notifier)
        .checkNow();

    final state = mounted.container.read(patchControllerProvider);
    expect(state.supported, isTrue);
    expect(state.strategy, 'so');
    expect(state.signed, isTrue);
    expect(state.acceptedSeq, 3);
    expect(state.installedBuild, 18);
    expect(state.checkedAt, isNotNull);
    expect(summary, isNotEmpty);
  });

  test('an unsupported build says so instead of failing quietly', () async {
    final mounted = await mount(available: false);
    final summary = await mounted.container
        .read(patchControllerProvider.notifier)
        .checkNow();

    expect(mounted.container.read(patchControllerProvider).supported, isFalse);
    expect(summary, contains('لا تدعم'));
    expect(mounted.engine.installs, 0);
  });

  test('a 32-bit device never looks for, or gets, a patch', () async {
    // flutter_patcher hosts are arm64-v8a only, so a 32-bit install has no
    // patch that could ever apply to it. It must not even read the catalog:
    // being handed the arm64 file is precisely what this rules out.
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('{}', 404);
    });
    final mounted = await mount(abi: AndroidAbi.arm32, client: client);

    final summary = await mounted.container
        .read(patchControllerProvider.notifier)
        .checkNow();

    expect(summary, contains('لا تدعم'));
    expect(mounted.container.read(patchControllerProvider).supported, isFalse);
    expect(requests, 0, reason: 'the catalog is never read on this ABI');
    expect(mounted.engine.availabilityChecks, 0);
    expect(mounted.engine.installs, 0);
  });

  test('a 32-bit cold start reports its truth without the engine', () async {
    final mounted = await mount(abi: AndroidAbi.arm32);

    final whatsNew = await mounted.container
        .read(patchControllerProvider.notifier)
        .boot();

    expect(whatsNew, isNull);
    expect(mounted.container.read(patchControllerProvider).supported, isFalse);
    expect(mounted.engine.availabilityChecks, 0);
  });

  test('a cold start inside the floor skips the check', () async {
    // A cold start used to re-read the catalog on every single launch. It now
    // skips a check that ran within coldStartFloor (+ jitter), so an app that
    // Android kills and reopens all day stops re-fetching on every open.
    final mounted = await mount(
      prefs: <String, Object>{
        PatchController.lastCheckKey: DateTime.now().millisecondsSinceEpoch,
      },
    );

    await mounted.container
        .read(patchControllerProvider.notifier)
        .checkOnStart();

    expect(
      mounted.container.read(patchControllerProvider).phase,
      PatchPhase.idle,
    );
    expect(mounted.engine.installs, 0);
  });

  test('a cold start past the floor checks again, so a hotfix lands', () async {
    // The original bug this guards: the APK updater's long cooldown must never
    // silence the OTA channel. The floor is 5 minutes plus at most 179s of
    // jitter, so ten minutes is unambiguously past it.
    final mounted = await mount(
      prefs: <String, Object>{
        PatchController.lastCheckKey: DateTime.now()
            .subtract(const Duration(minutes: 10))
            .millisecondsSinceEpoch,
      },
    );

    await mounted.container
        .read(patchControllerProvider.notifier)
        .checkOnStart();

    expect(
      mounted.container.read(patchControllerProvider).phase,
      PatchPhase.pendingRestart,
    );
    expect(mounted.engine.installs, 1);
  });

  test('a resume inside the cooldown does nothing', () async {
    var requests = 0;
    final mounted = await mount(
      prefs: <String, Object>{
        PatchController.lastCheckKey: DateTime.now().millisecondsSinceEpoch,
      },
      client: MockClient((request) async {
        requests++;
        return http.Response('{}', 200);
      }),
    );

    await mounted.container.read(patchControllerProvider.notifier).maybeApply();

    expect(requests, 0);
    expect(mounted.engine.installs, 0);
  });

  test('a missing catalog is reported, not hidden', () async {
    final mounted = await mount(
      client: MockClient((request) async => http.Response('nope', 404)),
    );
    final summary = await mounted.container
        .read(patchControllerProvider.notifier)
        .checkNow();

    expect(summary, contains('لم يُنشر'));
    expect(mounted.engine.installs, 0);
  });

  test('reads the patch catalog from the CDN when GitHub fails', () async {
    final mounted = await mount(
      client: MockClient((request) async {
        if (request.url.host == 'github.com') {
          return http.Response('down', 503);
        }
        if (request.url.path.endsWith('patch.json')) {
          // Bytes, not a String: `http.Response(body, …)` would encode the
          // Arabic notes as Latin-1 and throw.
          return http.Response.bytes(utf8.encode(catalogJson()), 200);
        }
        return http.Response.bytes(patchBytes, 200);
      }),
    );

    await mounted.container.read(patchControllerProvider.notifier).checkNow();

    expect(
      mounted.container.read(patchControllerProvider).phase,
      PatchPhase.pendingRestart,
    );
    expect(mounted.engine.installs, 1);
  });

  test('reports one honest failure when every mirror is down', () async {
    final mounted = await mount(
      client: MockClient((request) async => http.Response('down', 503)),
    );

    await mounted.container.read(patchControllerProvider.notifier).checkNow();

    final state = mounted.container.read(patchControllerProvider);
    expect(state.phase, PatchPhase.failed);
    expect(state.failureKind, UpdateFailureKind.server);
    expect(state.result, isNull);
    expect(mounted.engine.installs, 0);
  });

  test('an already-accepted sequence is not offered again', () async {
    final mounted = await mount(seq: 5, acceptedSeq: 12);
    await mounted.container.read(patchControllerProvider.notifier).checkNow();

    expect(mounted.engine.installs, 0);
    expect(
      mounted.container.read(patchControllerProvider).result,
      contains('لا يوجد'),
    );
  });

  test('steps aside when a newer full release is available', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final dir = await tempDir();
    var catalogRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('update.json')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'versionName': '0.8.0',
            'versionCode': 22,
            'apkUrl':
                'https://github.com/7sn-17/khatwa/releases/download/v0.8.0/'
                'Khatwa.apk',
          }),
          200,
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

    await container.read(patchControllerProvider.notifier).checkNow();

    expect(container.read(patchControllerProvider).phase, PatchPhase.idle);
    expect(engine.installs, 0);
    expect(catalogRequests, 0, reason: 'must not patch behind a release');
  });

  test('does nothing when the build cannot take patches', () async {
    var requests = 0;
    final mounted = await mount(
      available: false,
      client: MockClient((request) async {
        requests++;
        return http.Response('{}', 200);
      }),
    );

    await mounted.container.read(patchControllerProvider.notifier).checkNow();

    expect(mounted.container.read(patchControllerProvider).supported, isFalse);
    expect(mounted.engine.installs, 0);
    expect(requests, 0);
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
    expect(container.read(patchControllerProvider).bootStatus, 'patched');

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

  test(
    'a circuit-breaker rollback recovers silently on the same cold start',
    () async {
      final mounted = await mount(
        acceptedSeq: 900,
        rejectBlacklistedUntilCleared: true,
        boot: PatchBootReport(
          status: 'droppedCircuitBreaker',
          patchSeq: 900,
          healthy: false,
          crashCount: 3,
          recordedAt: DateTime(2026, 12, 31, 20),
        ),
        prefs: <String, Object>{
          PatchController.launchedKey: true,
          PatchController.pendingSeqKey: 900,
          PatchController.lastKnownSeqKey: 900,
          PatchController.lastCheckKey: DateTime.now().millisecondsSinceEpoch,
        },
      );
      final controller = mounted.container.read(
        patchControllerProvider.notifier,
      );

      expect(await controller.boot(), isNull);
      expect(mounted.engine.clearBlacklistCalls, 0);
      await controller.checkOnStart();

      final state = mounted.container.read(patchControllerProvider);
      expect(mounted.engine.clearBlacklistCalls, greaterThanOrEqualTo(1));
      expect(mounted.engine.installs, 1);
      expect(mounted.engine.rollbackCalls, 0);
      expect(state.silent, isTrue);
      expect(state.shouldShowBanner, isFalse);
      expect(state.lastRecoverySucceeded, isTrue);
      expect(state.lastRecoveryReason, PatchBootReason.circuitBreaker);
      expect(state.bootCrashCount, 3);
      expect(mounted.prefs.getInt(PatchController.pendingSeqKey), isNull);
      expect(mounted.prefs.getInt(PatchController.lastKnownSeqKey), 900);
      final diag = jsonDecode(
        mounted.prefs.getString(PatchController.diagnosticKey)!,
      ) as Map<String, dynamic>;
      expect(diag['bootReason'], 'circuitBreaker');
      expect(diag['recoverySucceeded'], isTrue);
      expect(diag['recoveryResult'], 'installed:900');
    },
  );

  test(
    'a deleted staged patch file is detected and downloaded again on boot',
    () async {
      final mounted = await mount(
        boot: const PatchBootReport(
          status: 'patched',
          patchSeq: 900,
          healthy: true,
        ),
        prefs: <String, Object>{
          PatchController.launchedKey: true,
          PatchController.lastKnownSeqKey: 900,
          PatchController.installedFileNameKey: '18-arm64-v8a.fptc',
          PatchController.lastCheckKey: DateTime.now().millisecondsSinceEpoch,
        },
      );
      final controller = mounted.container.read(
        patchControllerProvider.notifier,
      );
      expect(
        File('${mounted.directory.path}/18-arm64-v8a.fptc').existsSync(),
        isFalse,
      );

      await controller.boot();
      final afterBoot = mounted.container.read(patchControllerProvider);
      expect(afterBoot.bootReason, PatchBootReason.missingFile);
      expect(afterBoot.patchFilePresent, isFalse);

      await controller.checkOnStart();
      final state = mounted.container.read(patchControllerProvider);
      expect(mounted.engine.installs, 1);
      expect(state.lastRecoverySucceeded, isTrue);
      expect(state.silent, isTrue);
      expect(state.shouldShowBanner, isFalse);
      expect(
        File('${mounted.directory.path}/18-arm64-v8a.fptc').existsSync(),
        isTrue,
      );
      expect(
        File('${mounted.directory.path}/18-arm64-v8a.fptc').lengthSync(),
        patchBytes.length,
      );
    },
  );

  test(
    'one failed start retries the same patch instead of blacklisting it',
    () async {
      final mounted = await mount(
        boot: const PatchBootReport(
          status: 'soBootFailed',
          patchSeq: 900,
          healthy: false,
          crashCount: 1,
        ),
        prefs: <String, Object>{
          PatchController.launchedKey: true,
          PatchController.pendingSeqKey: 900,
          PatchController.lastKnownSeqKey: 900,
          PatchController.installedFileNameKey: '18-arm64-v8a.fptc',
          PatchController.lastCheckKey: DateTime.now().millisecondsSinceEpoch,
        },
      );
      final staged = File('${mounted.directory.path}/18-arm64-v8a.fptc');
      await staged.writeAsBytes(patchBytes);
      final controller = mounted.container.read(
        patchControllerProvider.notifier,
      );

      expect(await controller.boot(), isNull);
      final afterBoot = mounted.container.read(patchControllerProvider);
      expect(afterBoot.bootReason, PatchBootReason.bootFailed);
      expect(afterBoot.bootCrashCount, 1);
      expect(mounted.prefs.getInt(PatchController.pendingSeqKey), isNull);

      await controller.checkOnStart();
      final state = mounted.container.read(patchControllerProvider);
      expect(mounted.engine.clearBlacklistCalls, 0);
      expect(mounted.engine.installs, 1);
      expect(state.lastRecoverySucceeded, isTrue);
      expect(state.silent, isTrue);
      expect(state.shouldShowBanner, isFalse);
      expect(mounted.prefs.getInt(PatchController.lastKnownSeqKey), 900);
    },
  );

  test(
    'a missing native patch with a healthy boot still recovers silently',
    () async {
      final mounted = await mount(
        boot: const PatchBootReport(
          status: 'patched',
          patchSeq: 900,
          healthy: true,
        ),
        prefs: <String, Object>{
          PatchController.launchedKey: true,
          PatchController.lastKnownSeqKey: 900,
          PatchController.installedFileNameKey: '18-arm64-v8a.fptc',
        },
      );
      final controller = mounted.container.read(
        patchControllerProvider.notifier,
      );
      await controller.boot();
      final afterBoot = mounted.container.read(patchControllerProvider);
      expect(afterBoot.bootReason, PatchBootReason.missingFile);
      expect(afterBoot.lastRecoveryReason, PatchBootReason.missingFile);
    },
  );

  test('normal background patch install is not marked silent', () async {
    final mounted = await mount();
    await mounted.container.read(patchControllerProvider.notifier).checkNow();
    final state = mounted.container.read(patchControllerProvider);
    expect(state.silent, isFalse);
    expect(state.shouldShowBanner, isTrue);
  });
}
