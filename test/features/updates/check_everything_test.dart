import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/application/check_everything.dart';

/// The **one** update action (owner, 2026-12-13): the Settings row checks the
/// full release and the fast update in that order, silently, and a full release
/// makes the patch channel step aside so the member is never shown two prompts.
void main() {
  late List<String> calls;
  late bool releaseAvailable;

  setUp(() {
    calls = <String>[];
    releaseAvailable = false;
  });

  Future<void> run() => checkEverything(
    checkRelease: () async => calls.add('apk'),
    releaseAvailable: () => releaseAvailable,
    checkPatch: () async => calls.add('patch'),
  );

  test('no full release: both channels are asked, APK first', () async {
    await run();

    expect(calls, <String>['apk', 'patch']);
  });

  test('a full release wins, and the patch channel never looks', () async {
    releaseAvailable = true;

    await run();

    expect(calls, <String>['apk']);
  });

  test('the patch channel runs after the release check has settled', () async {
    // Order matters: the step-aside reads the release state *after* the check,
    // so a slow release check must be awaited, never raced.
    final seen = <String>[];
    await checkEverything(
      checkRelease: () async {
        await Future<void>.delayed(Duration.zero);
        seen.add('release-done');
      },
      releaseAvailable: () => false,
      checkPatch: () async => seen.add('patch'),
    );

    expect(seen, <String>['release-done', 'patch']);
  });
}
