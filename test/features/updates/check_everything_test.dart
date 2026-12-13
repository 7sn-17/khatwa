import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/application/check_everything.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/application/update_state.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:mocktail/mocktail.dart';

class _MockUpdates extends Mock implements UpdateController {}

class _MockPatches extends Mock implements PatchController {}

/// The **one** update action (owner, 2026-12-13): the Settings row checks the
/// full release and the fast update in that order, silently, and a full release
/// makes the patch channel step aside so the member is never shown two prompts.
void main() {
  late _MockUpdates updates;
  late _MockPatches patches;
  late List<String> calls;

  setUp(() {
    updates = _MockUpdates();
    patches = _MockPatches();
    calls = <String>[];
    when(() => updates.check(force: true)).thenAnswer((_) async {
      calls.add('apk');
    });
    when(() => patches.checkNow()).thenAnswer((_) async {
      calls.add('patch');
    });
  });

  test('no full release: both channels are asked, APK first', () async {
    when(() => updates.state).thenReturn(const UpdateState());

    await checkEverything(updates: updates, patches: patches);

    expect(calls, <String>['apk', 'patch']);
  });

  test('a full release wins, and the patch channel never looks', () async {
    when(() => updates.state).thenReturn(
      const UpdateState(
        status: UpdateStatus.available,
        manifest: UpdateManifest(
          versionName: '1.0.9',
          versionCode: 9,
          apkUrl: 'https://example.test/Khatwa.apk',
        ),
      ),
    );

    await checkEverything(updates: updates, patches: patches);

    expect(calls, <String>['apk']);
    verifyNever(() => patches.checkNow());
  });

  test('a failed APK check still gives the patch channel its turn', () async {
    // The check itself does not throw (the controller records the failure), so
    // the OTA channel is reached — a bad mirror must not silence patching.
    when(() => updates.state).thenReturn(
      const UpdateState(status: UpdateStatus.failed, error: 'offline'),
    );

    await checkEverything(updates: updates, patches: patches);

    expect(calls, <String>['apk', 'patch']);
  });
}
