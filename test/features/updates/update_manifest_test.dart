import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/domain/android_abi.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';

void main() {
  test('parses our update.json manifest', () {
    final manifest = UpdateManifest.fromJson(const {
      'versionName': '0.2.0',
      'versionCode': 5,
      'apkUrl': 'https://e/Khatwa.apk',
      'notes': 'ملاحظات',
      'pageUrl': 'https://e/tag',
      'publishedAt': '2026-12-07T00:00:00Z',
    });

    expect(manifest.versionName, '0.2.0');
    expect(manifest.versionCode, 5);
    expect(manifest.notes, 'ملاحظات');
    expect(manifest.version?.label, '0.2.0');
    expect(manifest.publishedAt, isNotNull);
  });

  test('a release is newer by versionCode when the version matches', () {
    final installed = AppVersion.tryParse('0.1.0+1')!;
    final manifest = UpdateManifest.fromJson(const {
      'versionName': '0.1.0',
      'versionCode': 2,
      'apkUrl': 'https://e/Khatwa.apk',
    });

    expect(manifest.isNewerThan(installed), isTrue);
  });

  test('the GitHub fallback prefers the arm64 APK asset', () {
    final manifest = UpdateManifest.fromGitHubRelease(const {
      'tag_name': 'v0.3.0',
      'html_url': 'https://e/tag',
      'assets': [
        {
          'name': 'app-armeabi-v7a-release.apk',
          'browser_download_url': 'https://e/a7.apk',
        },
        {
          'name': 'app-arm64-v8a-release.apk',
          'browser_download_url': 'https://e/a64.apk',
        },
      ],
    });

    expect(manifest.apkUrl, 'https://e/a64.apk');
    expect(manifest.versionName, '0.3.0');
  });

  // -------------------------------------------------------------------------
  // One release, two APKs: each device must be given the one it can install.
  // An APK without the device's own native libraries is one Android refuses,
  // so "the right URL" is a correctness rule, not a preference.
  // -------------------------------------------------------------------------
  const catalog = <String, dynamic>{
    'versionName': '1.0.2',
    'versionCode': 3,
    'apkUrl': 'https://e/Khatwa.apk',
    'apkUrls': <String, String>{
      'arm64-v8a': 'https://e/Khatwa.apk',
      'armeabi-v7a': 'https://e/Khatwa-armeabi-v7a.apk',
    },
  };

  test('a 64-bit device is offered the arm64 build', () {
    final manifest = UpdateManifest.fromJson(catalog, abi: AndroidAbi.arm64);
    expect(manifest.apkUrl, 'https://e/Khatwa.apk');
    expect(manifest.apkUrls['arm64-v8a'], 'https://e/Khatwa.apk');
  });

  test('a 32-bit device is offered its own build, never the 64-bit one', () {
    final manifest = UpdateManifest.fromJson(catalog, abi: AndroidAbi.arm32);
    expect(manifest.apkUrl, 'https://e/Khatwa-armeabi-v7a.apk');
  });

  test('a 32-bit device is offered nothing when there is no build for it', () {
    // An older catalog carries only the generic (arm64) URL; promising it to a
    // 32-bit phone would promise an install Android will refuse.
    final manifest = UpdateManifest.fromJson(const {
      'versionName': '1.0.2',
      'versionCode': 3,
      'apkUrl': 'https://e/Khatwa.apk',
    }, abi: AndroidAbi.arm32);

    expect(manifest.apkUrl, isEmpty);
    expect(manifest.apkUrls, isEmpty);
    // Still a readable document, and still newer than what is installed: the
    // repository turns the empty URL into "up to date", never into an error.
    expect(manifest.version?.label, '1.0.2');
    expect(manifest.isNewerThan(AppVersion.tryParse('1.0.1+2')!), isTrue);
  });

  test('an entry for another architecture is not borrowed', () {
    final manifest = UpdateManifest.fromJson(const {
      'versionName': '1.0.2',
      'versionCode': 3,
      'apkUrls': <String, String>{'armeabi-v7a': 'https://e/arm.apk'},
    }, abi: AndroidAbi.arm64);

    expect(manifest.apkUrl, isEmpty);
    expect(manifest.versionCode, 3);
  });

  // The dual-track release (owner, 2026-12-13): 1.0.2+4 was hot-fixed over the
  // air on arm64, while the 32-bit build went out as a full APK under a new
  // version. One catalog has to say both things at once, and it does: the map
  // is authoritative, so a 64-bit phone on the patched build is "up to date"
  // (the patch already delivered the change) and never downloads an APK over
  // itself, while a 32-bit phone — which cannot be patched — is handed 1.0.3.
  test('a 32-bit-only release offers a 64-bit device nothing', () {
    const dualTrack = <String, dynamic>{
      'versionName': '1.0.3',
      'versionCode': 5,
      // The legacy field still names the newest arm64 build: a client too old
      // to read `apkUrls` must never be handed a 32-bit file.
      'apkUrl': 'https://e/v1.0.2/Khatwa.apk',
      'apkUrls': <String, String>{
        'armeabi-v7a': 'https://e/v1.0.3/Khatwa-armeabi-v7a.apk',
      },
    };

    final arm64 = UpdateManifest.fromJson(dualTrack, abi: AndroidAbi.arm64);
    expect(arm64.apkUrl, isEmpty);
    final arm32 = UpdateManifest.fromJson(dualTrack, abi: AndroidAbi.arm32);
    expect(arm32.apkUrl, 'https://e/v1.0.3/Khatwa-armeabi-v7a.apk');
  });

  test('a legacy single-APK catalog still updates a 64-bit device', () {
    const legacy = <String, dynamic>{
      'versionName': '0.9.0',
      'versionCode': 1,
      'apkUrl': 'https://e/Khatwa.apk',
    };

    expect(
      UpdateManifest.fromJson(legacy, abi: AndroidAbi.arm64).apkUrl,
      'https://e/Khatwa.apk',
    );
    // A 32-bit phone was never published that build, and is told so.
    expect(
      UpdateManifest.fromJson(legacy, abi: AndroidAbi.arm32).apkUrl,
      isEmpty,
    );
  });

  test('the GitHub fallback gives a 32-bit device its own asset', () {
    final manifest = UpdateManifest.fromGitHubRelease(const {
      'tag_name': 'v1.0.2',
      'assets': [
        {'name': 'Khatwa.apk', 'browser_download_url': 'https://e/a64.apk'},
        {
          'name': 'Khatwa-armeabi-v7a.apk',
          'browser_download_url': 'https://e/a32.apk',
        },
      ],
    }, abi: AndroidAbi.arm32);

    expect(manifest.apkUrl, 'https://e/a32.apk');
  });

  test('the GitHub fallback never hands a 32-bit device a 64-bit APK', () {
    final manifest = UpdateManifest.fromGitHubRelease(const {
      'tag_name': 'v1.0.2',
      'assets': [
        {'name': 'Khatwa.apk', 'browser_download_url': 'https://e/a64.apk'},
      ],
    }, abi: AndroidAbi.arm32);

    expect(manifest.apkUrl, isEmpty);
  });
}
