#!/usr/bin/env python3
"""Prepare the generated `android/` project for a signed release build.

`android/` is not committed; the release workflow generates it with
`flutter create`, then runs this script to:

  * raise minSdk to 24 (needed by firebase_messaging and modern plugins),
  * add the INTERNET and POST_NOTIFICATIONS permissions the Flutter template
    only declares for debug/profile builds (without INTERNET a release APK
    cannot reach Supabase at all),
  * add the FCM installation-id meta-data the release build needs,
  * register the Google OAuth deep link and the Arabic app label,
  * enable Android predictive back (`enableOnBackInvokedCallback`), so the
    system back gesture animates and Flutter's PopScope drives it,
  * apply the Google Services Gradle plugin and require `google-services.json`
    for a release build (it is gitignored; the release workflow writes it from a
    secret and validates it against `.env`),
  * write `key.properties` and decode the upload keystore from a secret.

Pass `--skip-keystore` for local debug builds: it patches minSdk, the deep link
and the label but leaves signing and Firebase alone (Gradle's debug key is used,
and a missing `google-services.json` is not fatal).

The APK is signed after the build with `apksigner` (see the workflow), so we do
not depend on the generated Gradle template's signing block. All inputs come
from environment variables; nothing secret is printed.
"""

from __future__ import annotations

import argparse
import base64
import os
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"


def fail(message: str) -> None:
    print(f"::error::{message}")
    gradle = ANDROID / "app" / "build.gradle.kts"
    if gradle.exists():
        print("----- generated android/app/build.gradle.kts -----")
        print(gradle.read_text(encoding="utf-8"))
    sys.exit(1)


def env(name: str) -> str:
    value = os.environ.get(name, "")
    if not value:
        fail(f"missing environment variable {name}")
    return value


def write_keystore_and_properties() -> None:
    keystore = ANDROID / "app" / "upload-keystore.jks"
    keystore.write_bytes(base64.b64decode(env("ANDROID_KEYSTORE_BASE64")))
    (ANDROID / "key.properties").write_text(
        "storePassword={store}\n"
        "keyPassword={key}\n"
        "keyAlias={alias}\n"
        "storeFile=upload-keystore.jks\n".format(
            store=env("ANDROID_STORE_PASSWORD"),
            key=env("ANDROID_KEY_PASSWORD"),
            alias=env("ANDROID_KEY_ALIAS"),
        ),
        encoding="utf-8",
    )
    print(f"keystore written ({keystore.stat().st_size} bytes)")


def patch_gradle() -> None:
    gradle = None
    for name in ("app/build.gradle.kts", "app/build.gradle"):
        candidate = ANDROID / name
        if candidate.exists():
            gradle = candidate
            break
    if gradle is None:
        fail("no app/build.gradle(.kts) found")

    text = gradle.read_text(encoding="utf-8")
    text = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 24", text)
    text = re.sub(
        r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 24", text
    )

    # Android's lintVitalAnalyzeRelease crashes on firebase_core
    # ("Unexpected failure during lint analysis ... a bug in lint"). Release
    # builds must not abort on that tool crash; correctness is still gated by
    # `flutter analyze` and the tests in the verify job.
    if "checkReleaseBuilds" not in text:
        if gradle.suffix == ".kts":
            lint = (
                "    lint {\n"
                "        checkReleaseBuilds = false\n"
                "        abortOnError = false\n"
                "    }\n"
            )
        else:
            lint = (
                "    lint {\n"
                "        checkReleaseBuilds false\n"
                "        abortOnError false\n"
                "    }\n"
            )
        index = text.find("android {")
        if index < 0:
            fail("android { block not found in the Gradle file")
        insert_at = text.find("\n", text.find("{", index)) + 1
        text = text[:insert_at] + lint + text[insert_at:]

    gradle.write_text(text, encoding="utf-8")
    print(f"patched {gradle.name} (minSdk 24 + release lint disabled)")


# The Flutter template declares these only in the debug/profile manifests, or
# not at all. A release build without INTERNET cannot reach Supabase; Android
# 13+ needs POST_NOTIFICATIONS to post FCM notifications.
MANIFEST_PERMISSIONS = (
    "android.permission.INTERNET",
    "android.permission.POST_NOTIFICATIONS",
)

# <meta-data> entries merged into the release <application>. Each tuple is
# (name, attribute, value); `attribute` is "value" for a literal or "resource"
# for an @drawable/@color reference.
#
#   * firebase_messaging uses the Firebase Installations API; without the first
#     entry the "API disabled" error aborts the FCM token fetch.
#   * the notification icon/colour are the fallbacks FCM uses when a message
#     carries no explicit icon — a release build without them shows a blank
#     white square in the status bar.
MANIFEST_META_DATA = (
    ("firebase_messaging_installation_id_enabled", "value", "true"),
    (
        "com.google.firebase.messaging.default_notification_icon",
        "resource",
        "@drawable/ic_notification",
    ),
    (
        "com.google.firebase.messaging.default_notification_color",
        "resource",
        "@color/notification_color",
    ),
)

GOOGLE_SERVICES_PLUGIN_VERSION = "4.4.2"


def patch_manifest() -> None:
    manifest = ANDROID / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest.exists():
        fail("AndroidManifest.xml not found")
    text = manifest.read_text(encoding="utf-8")
    added_permissions = []

    # Predictive back (Android 13+): without this the system back gesture does
    # not animate and the callback never fires; Flutter's PopScope needs it on.
    if "android:enableOnBackInvokedCallback" not in text:
        text = re.sub(
            r"(<application\b)",
            lambda match: (
                match.group(1)
                + '\n        android:enableOnBackInvokedCallback="true"'
            ),
            text,
            count=1,
        )
        print("patched AndroidManifest.xml (predictive back)")

    for permission in MANIFEST_PERMISSIONS:
        if f'android:name="{permission}"' in text:
            continue
        tag = f'    <uses-permission android:name="{permission}" />\n'
        text = re.sub(
            r"(<application)",
            lambda match, tag=tag: tag + match.group(1),
            text,
            count=1,
        )
        added_permissions.append(permission.rsplit(".", 1)[-1])

    if 'android:scheme="com.hasan.khatwa"' not in text:
        link = (
            "        <intent-filter>\n"
            '            <action android:name="android.intent.action.VIEW" />\n'
            '            <category android:name="android.intent.category.DEFAULT" />\n'
            '            <category android:name="android.intent.category.BROWSABLE" />\n'
            '            <data android:scheme="com.hasan.khatwa"\n'
            '                android:host="login-callback" />\n'
            "        </intent-filter>\n"
        )
        text = re.sub(
            r"(\s*)</activity>",
            lambda match: link + match.group(0),
            text,
            count=1,
        )
        text = text.replace('android:label="khatwa"', 'android:label="خطوة"')
        print("patched AndroidManifest.xml (deep link + label)")

    added_meta = []
    for name, attr, value in MANIFEST_META_DATA:
        if f'android:name="{name}"' in text:
            continue
        tag = f'    <meta-data android:name="{name}" android:{attr}="{value}" />\n'
        text = re.sub(
            r"(<application\b[^>]*>)",
            lambda match, tag=tag: f"{match.group(1)}\n{tag}",
            text,
            count=1,
        )
        added_meta.append(name)

    manifest.write_text(text, encoding="utf-8")
    if added_permissions:
        print(f"added permissions: {', '.join(added_permissions)}")
    if added_meta:
        print(f"added meta-data: {', '.join(added_meta)}")


def _insert_into_plugins_block(text: str, line: str) -> str:
    """Insert `line` just before the closing brace of the `plugins { }` block."""
    match = re.search(r"(?m)^plugins\s*\{", text)
    if match is None:
        return text
    depth = 1
    index = match.end()
    while index < len(text) and depth > 0:
        char = text[index]
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
        index += 1
    closing = index - 1
    return text[:closing] + line + text[closing:]


def patch_google_services(require: bool) -> None:
    services = ANDROID / "app" / "google-services.json"
    if not services.exists():
        if require:
            fail(
                "google-services.json is missing; a release build needs Firebase "
                "(FCM/Analytics/Crashlytics). Set the GOOGLE_SERVICES_JSON secret."
            )
        print(
            "no google-services.json: skipping the Firebase Android plugin "
            "(Firebase/FCM stay off, the app still starts)"
        )
        return

    settings = ANDROID / "settings.gradle.kts"
    app_gradle = ANDROID / "app" / "build.gradle.kts"
    if not settings.exists() or not app_gradle.exists():
        fail("expected Kotlin Gradle files for the google-services plugin")

    settings_text = settings.read_text(encoding="utf-8")
    if "com.google.gms.google-services" not in settings_text:
        settings_text = _insert_into_plugins_block(
            settings_text,
            '    id("com.google.gms.google-services") '
            f'version "{GOOGLE_SERVICES_PLUGIN_VERSION}" apply false\n',
        )
        settings.write_text(settings_text, encoding="utf-8")

    gradle_text = app_gradle.read_text(encoding="utf-8")
    if "com.google.gms.google-services" not in gradle_text:
        gradle_text = _insert_into_plugins_block(
            gradle_text,
            '    id("com.google.gms.google-services")\n',
        )
        app_gradle.write_text(gradle_text, encoding="utf-8")

    print("applied the google-services Gradle plugin")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--skip-keystore",
        action="store_true",
        help="patch minSdk, lint, deep link and label only (local debug builds)",
    )
    args = parser.parse_args()

    if not ANDROID.exists():
        fail("android/ does not exist; run `flutter create` first")
    if not args.skip_keystore:
        write_keystore_and_properties()
    patch_gradle()
    patch_manifest()
    patch_google_services(require=not args.skip_keystore)
    print("android configuration ready")


if __name__ == "__main__":
    main()