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
  * keep the retired display-fix reader in MainActivity: it still asks the
    engine to start without Impeller when a marker file exists, but the app
    writes no marker any more (the setting was removed, 2026-12-15) and the
    generated tree must not change — see `patch_main_activity`,
  * enable Android predictive back (`enableOnBackInvokedCallback`), so the
    system back gesture animates and Flutter's PopScope drives it,
  * add the local-reminder plumbing the release needs: the
    flutter_local_notifications receivers, the boot / exact-alarm / wake / vibrate
    permissions, the battery-optimisation permission behind the one-tap «توفير
    الطاقة» prompt, and core-library desugaring in Gradle,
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

    text = patch_desugaring(gradle, text)

    gradle.write_text(text, encoding="utf-8")
    print(
        f"patched {gradle.name} "
        "(minSdk 24 + release lint disabled + core-library desugaring)"
    )


# flutter_local_notifications schedules through java.time, which needs
# core-library desugaring on older Android. The plugin's README makes both
# Gradle changes a hard requirement, so a release without them builds but its
# scheduled reminders fail at runtime.
DESUGAR_JDK_LIBS_VERSION = "2.1.5"


def patch_desugaring(gradle: pathlib.Path, text: str) -> str:
    """Enable core-library desugaring for `flutter_local_notifications`.

    Handles the Kotlin DSL and the Groovy file, does nothing when a setting is
    already present, and fails loudly rather than producing a half-patched
    build file. A missing `dependencies { }` block is expected — the Flutter
    template has none — so one is appended.
    """
    kts = gradle.suffix == ".kts"

    if kts:
        enabled_line = "        isCoreLibraryDesugaringEnabled = true\n"
        new_block = (
            "    compileOptions {\n"
            "        isCoreLibraryDesugaringEnabled = true\n"
            "    }\n"
        )
        dependency_line = (
            'coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:'
            + DESUGAR_JDK_LIBS_VERSION
            + '")'
        )
    else:
        enabled_line = "        coreLibraryDesugaringEnabled true\n"
        new_block = (
            "    compileOptions {\n"
            "        coreLibraryDesugaringEnabled true\n"
            "    }\n"
        )
        dependency_line = (
            "coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:"
            + DESUGAR_JDK_LIBS_VERSION
            + "'"
        )

    if (
        "isCoreLibraryDesugaringEnabled" not in text
        and "coreLibraryDesugaringEnabled" not in text
    ):
        if re.search(r"(?m)^\s*compileOptions\s*\{", text):
            text = _insert_before_block_close(
                text, r"(?m)^\s*compileOptions\s*\{", enabled_line
            )
        else:
            text = _insert_before_block_close(text, r"(?m)^android\s*\{", new_block)

    if "desugar_jdk_libs" not in text:
        if re.search(r"(?m)^dependencies\s*\{", text):
            text = _insert_before_block_close(
                text, r"(?m)^dependencies\s*\{", f"    {dependency_line}\n"
            )
        else:
            text = (
                text.rstrip("\n")
                + "\n\ndependencies {\n"
                + f"    {dependency_line}\n"
                + "}\n"
            )

    return text


# The Flutter template declares these only in the debug/profile manifests, or
# not at all. A release build without INTERNET cannot reach Supabase; Android
# 13+ needs POST_NOTIFICATIONS to post FCM notifications. The next four belong to
# the local wird reminders (flutter_local_notifications): RECEIVE_BOOT_COMPLETED
# so the plugin can re-arm a reminder after a reboot, SCHEDULE_EXACT_ALARM so it
# can fire on time, and WAKE_LOCK + VIBRATE so it can wake the screen and buzz.
# The last one is what makes «توفير الطاقة» a single tap: Android only shows the
# direct "allow this app to run unrestricted" dialog to an app that declares it
# (see RemindersScreen._openBatterySettings, which falls back to the battery
# settings list when the system refuses).
MANIFEST_PERMISSIONS = (
    "android.permission.INTERNET",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    "android.permission.SCHEDULE_EXACT_ALARM",
    "android.permission.WAKE_LOCK",
    "android.permission.VIBRATE",
    "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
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

# The two receivers flutter_local_notifications' README requires inside
# <application>, copied verbatim: the first shows an alarm the device scheduled,
# the second re-arms them after a reboot or an app update (without it a
# scheduled reminder silently survives only until the next restart). Both must
# stay unexported. The marker is the class name used to avoid adding a receiver
# twice.
NOTIFICATIONS_RECEIVER_PACKAGE = "com.dexterous.flutterlocalnotifications"

MANIFEST_RECEIVERS = (
    (
        "ScheduledNotificationReceiver",
        '    <receiver android:exported="false" '
        f'android:name="{NOTIFICATIONS_RECEIVER_PACKAGE}'
        '.ScheduledNotificationReceiver" />\n',
    ),
    (
        "ScheduledNotificationBootReceiver",
        '    <receiver android:exported="false" '
        f'android:name="{NOTIFICATIONS_RECEIVER_PACKAGE}'
        '.ScheduledNotificationBootReceiver">\n'
        "        <intent-filter>\n"
        '            <action android:name='
        '"android.intent.action.BOOT_COMPLETED" />\n'
        '            <action android:name='
        '"android.intent.action.MY_PACKAGE_REPLACED" />\n'
        '            <action android:name='
        '"android.intent.action.QUICKBOOT_POWERON" />\n'
        '            <action android:name='
        '"com.htc.intent.action.QUICKBOOT_POWERON" />\n'
        "        </intent-filter>\n"
        "    </receiver>\n",
    ),
)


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

    added_receivers = []
    for marker, tag in MANIFEST_RECEIVERS:
        if marker in text:
            continue
        text = re.sub(
            r"(<application\b[^>]*>)",
            lambda match, tag=tag: f"{match.group(1)}\n{tag}",
            text,
            count=1,
        )
        added_receivers.append(marker)

    manifest.write_text(text, encoding="utf-8")
    if added_permissions:
        print(f"added permissions: {', '.join(added_permissions)}")
    if added_meta:
        print(f"added meta-data: {', '.join(added_meta)}")
    if added_receivers:
        print(f"added receivers: {', '.join(added_receivers)}")


# --- MainActivity: the retired «إصلاح التشوهات البصرية» switch ---------------
#
# The setting itself is gone (owner, 2026-12-15): Appearance has no switch, and
# nothing in the app writes the marker any more. **This generated Kotlin stays
# exactly as it is**, deliberately: the `android/` tree it produces is part of
# every installed host's identity, and a patch job whose `android/` differs
# fails with `PATCH_NATIVE_CHANGE` — tidying this reader away would make the
# releases already on phones un-patchable. Nothing creates the file, so the
# branch is inert and the engine starts on its own default (Impeller on).
#
# Why it was Kotlin and not a manifest entry: a `<meta-data>` value is baked
# into the APK at build time, while the member's choice is made on the phone,
# and the launcher cannot read Flutter's preferences. Impeller is chosen once,
# when the engine is created — before any Dart runs — so the only place that
# could decide was the Activity that creates the engine, and the first thing it
# can read is its own Intent. `enable-impeller=false` is one of the engine flags
# the Android embedding understands (`FlutterEngineFlags.ENABLE_IMPELLER`) and
# it is allowed in release builds.
#
# The marker was written into the app's *support* directory, which on Android is
# `filesDir` — the directory `filesDir` names here. Keep the name in step with
# anything that ever writes it again; DISPLAY_FIX_MARKER below is also how this
# script recognises its own work.

DISPLAY_FIX_MARKER = "display_fix.marker"

MAIN_ACTIVITY_TEMPLATE = '''{package}

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {{
    override fun onCreate(savedInstanceState: Bundle?) {{
        // «إصلاح التشوهات البصرية»: when the member turned the fix on, the
        // marker exists and the engine must start without Impeller. This runs
        // before super.onCreate, which is what builds the engine's flags.
        try {{
            val marker = java.io.File(filesDir, "{marker}")
            if (marker.exists()) intent?.putExtra("enable-impeller", false)
        }} catch (_: Exception) {{
            // A marker we cannot read is a fix we do not apply: never let this
            // stop the app from opening.
        }}
        super.onCreate(savedInstanceState)
    }}
}}
'''


def patch_main_activity() -> None:
    """Rewrite MainActivity so the display-fix marker reaches the engine.

    The generated template is a one-line class, so the file is replaced rather
    than edited, and its package declaration is preserved. Idempotent: a file
    that already mentions the marker is left alone.
    """
    candidates = sorted(ANDROID.glob("app/src/main/kotlin/**/MainActivity.kt"))
    if not candidates:
        fail("MainActivity.kt not found; cannot wire the display-fix flag")
    activity = candidates[0]
    original = activity.read_text(encoding="utf-8")
    if DISPLAY_FIX_MARKER in original:
        print("MainActivity already carries the display-fix flag")
        return
    match = re.search(r"(?m)^\s*package\s+([\w.]+)", original)
    if match is None:
        fail("MainActivity.kt has no package declaration")
    activity.write_text(
        MAIN_ACTIVITY_TEMPLATE.format(
            package=f"package {match.group(1)}",
            marker=DISPLAY_FIX_MARKER,
        ),
        encoding="utf-8",
    )
    print("patched MainActivity.kt (display-fix engine flag)")


def _insert_before_block_close(text: str, block: str, line: str) -> str:
    """Insert `line` just before the closing brace of the first `block` matched.

    `block` is a regex for the block's opening line and its `{`; the matching
    closing brace is found by brace depth. `line` is inserted at the start of
    the closing brace's own line, so the brace keeps its indentation (only the
    `compileOptions { }` block inside `android { }` is indented). An unmatched
    or unbalanced block fails loudly rather than half-patching the file.
    """
    match = re.search(block, text)
    if match is None:
        fail(f"could not find {block!r} in the Gradle file")
    depth = 1
    index = match.end()
    while index < len(text) and depth > 0:
        char = text[index]
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
        index += 1
    if depth != 0:
        fail(f"unbalanced braces after {block!r} in the Gradle file")
    closing = index - 1
    line_start = text.rfind("\n", 0, closing) + 1
    insert_at = line_start if text[line_start:closing].strip() == "" else closing
    return text[:insert_at] + line + text[insert_at:]


def _insert_into_plugins_block(text: str, line: str) -> str:
    """Insert `line` just before the closing brace of the `plugins { }` block."""
    if re.search(r"(?m)^plugins\s*\{", text) is None:
        return text
    return _insert_before_block_close(text, r"(?m)^plugins\s*\{", line)


# The engine artifacts — `io.flutter:<abi>_release` — are published to Maven
# Central, which throttles a shared runner's IP with HTTP 429 often enough that
# three 1.0.3 builds came out without their 32-bit APK. Flutter's own bucket
# serves the same coordinates (pom + jar) and is not rate-limited.
ENGINE_MAVEN = (
    'maven { url = uri("https://storage.googleapis.com/download.flutter.io") }'
)


def patch_engine_repository() -> None:
    """Put Flutter's engine bucket **first** in the repositories Gradle uses.

    `io.flutter:<abi>_release` lives on Maven Central, which throttles a shared
    runner's IP with `429` often enough that three 1.0.3 builds came out without
    their 32-bit APK. Flutter's own bucket serves the same coordinates (pom +
    jar, 41.7 MB) and is not rate-limited, so it is declared **first**: Gradle
    asks repositories in the order they are declared, the engine comes from the
    bucket, and everything else (AndroidX, Firebase, plugins) still resolves from
    Google/Central — an artifact the bucket lacks simply falls through.

    **Two template shapes exist**, and this handles both so a Flutter bump
    cannot turn the fix into a silent no-op:

    * `allprojects { repositories { … } }` in `android/build.gradle.kts` — what
      Flutter 3.50 writes, and where the app's dependencies actually resolve;
    * a `dependencyResolutionManagement { repositories { … } }` block in
      `settings.gradle.kts`, which newer Android templates use.

    A Gradle **init script** cannot do this: with `PREFER_SETTINGS`, a repository
    added from settings context is rejected outright ("repository 'maven' was
    added by settings file") — the first attempt, and a lesson worth keeping.
    """
    candidates = (
        ("build.gradle.kts", r"allprojects\s*\{"),
        ("build.gradle.kts", r"subprojects\s*\{"),
        ("settings.gradle.kts", r"dependencyResolutionManagement\s*\{"),
    )
    for name, block_pattern in candidates:
        path = ANDROID / name
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        if "download.flutter.io" in text:
            return
        block = re.search(rf"(?m)^(?:{block_pattern})", text)
        if block is None:
            continue
        repositories = re.search(
            r"\n([ \t]*)repositories\s*\{", text[block.end() :]
        )
        if repositories is None:
            continue
        indent = f"{repositories.group(1)}    "
        insert_at = block.end() + repositories.end()
        path.write_text(
            text[:insert_at] + f"\n{indent}{ENGINE_MAVEN}" + text[insert_at:],
            encoding="utf-8",
        )
        print(f"pinned Flutter's engine bucket first in {name} ({block_pattern})")
        return
    fail(
        "no repositories block to pin the engine bucket in — the Flutter Gradle "
        "template changed; see docs/OTA.md (the engine repository)."
    )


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
        help=(
            "patch minSdk, lint, deep link, label and reminder plumbing only "
            "(local debug builds)"
        ),
    )
    parser.add_argument(
        "--engine-bucket",
        action="store_true",
        help=(
            "only add Flutter's engine bucket to the repositories, then stop "
            "(for a plain build that must not meet Maven Central's 429). Never "
            "use it for a flutter_patcher host — see docs/OTA.md."
        ),
    )
    args = parser.parse_args()

    if not ANDROID.exists():
        fail("android/ does not exist; run `flutter create` first")
    if args.engine_bucket:
        # The bucket's engine is *not* byte-identical to Central's, and the
        # patcher verifies the .so against the engine manifest before injecting
        # (ENGINE_INJECTION_FAILED). So this is opt-in, for a plain build only.
        patch_engine_repository()
        return
    if not args.skip_keystore:
        write_keystore_and_properties()
    patch_gradle()
    patch_manifest()
    patch_main_activity()
    patch_google_services(require=not args.skip_keystore)
    print("android configuration ready")


if __name__ == "__main__":
    main()

# --- compileSdk 37 ----------------------------------------------------------
# The AndroidX libraries the current resolution brings in (androidx.core 1.19,
# and flutter_local_notifications through it) require compileSdk 37, while
# Flutter's own default is still 36 — which fails `:app:checkReleaseAarMetadata`
# at build time. Raised here, right before the build resolves dependencies;
# minSdk and targetSdk are untouched.
from pathlib import Path
_gradle = Path(__file__).resolve().parents[1] / "android" / "app" / "build.gradle.kts"
if _gradle.exists():
    _text = _gradle.read_text()
    _text = _text.replace("compileSdk = flutter.compileSdkVersion", "compileSdk = 37")
    _text = _text.replace("compileSdkVersion flutter.compileSdkVersion", "compileSdkVersion 37")
    _gradle.write_text(_text)
