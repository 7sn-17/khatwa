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
import shutil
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
    text = patch_workmanager_dependency(gradle, text)
    text = patch_media3_dependencies(gradle, text)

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

# The timezone receiver talks to WorkManager directly from Kotlin; the plugin
# pulls this same version in as an implementation dependency, which is not on
# the app module's compile classpath by itself. Pinned to workmanager_android
# 0.10.9's version (pubspec.lock).
WORKMANAGER_WORK_VERSION = "2.11.2"

# Media3 is the current Android media-session/playback standard. The native
# KhatwaPlaybackService is a MediaSessionService backed by ExoPlayer.
MEDIA3_VERSION = "1.5.1"


def patch_workmanager_dependency(gradle: pathlib.Path, text: str) -> str:
    """Expose androidx.work to the app module for PrayerTimezoneReceiver."""
    if "androidx.work:work-runtime" in text:
        return text
    if gradle.suffix == ".kts":
        line = (
            'implementation("androidx.work:work-runtime:'
            + WORKMANAGER_WORK_VERSION
            + '")'
        )
    else:
        line = (
            "implementation 'androidx.work:work-runtime:"
            + WORKMANAGER_WORK_VERSION
            + "'"
        )
    if re.search(r"(?m)^dependencies\s*\{", text):
        return _insert_before_block_close(
            text, r"(?m)^dependencies\s*\{", f"    {line}\n"
        )
    return (
        text.rstrip("\n")
        + "\n\ndependencies {\n"
        + f"    {line}\n"
        + "}\n"
    )


def patch_media3_dependencies(gradle: pathlib.Path, text: str) -> str:
    """Expose Media3 ExoPlayer + Session to the native playback service."""
    if "androidx.media3:media3-exoplayer" in text:
        return text
    kts = gradle.suffix == ".kts"
    if kts:
        lines = (
            f'    implementation("androidx.media3:media3-exoplayer:{MEDIA3_VERSION}")\n'
            f'    implementation("androidx.media3:media3-session:{MEDIA3_VERSION}")\n'
        )
    else:
        lines = (
            "    implementation 'androidx.media3:media3-exoplayer:"
            + MEDIA3_VERSION
            + "'\n"
            "    implementation 'androidx.media3:media3-session:"
            + MEDIA3_VERSION
            + "'\n"
        )
    if re.search(r"(?m)^dependencies\s*\{", text):
        return _insert_before_block_close(
            text, r"(?m)^dependencies\s*\{", lines
        )
    return text.rstrip("\n") + "\n\ndependencies {\n" + lines + "}\n"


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
    # The QCF download sweeper is a foreground service (see QcfDownloadService):
    # Android 14+ requires the typed DATA_SYNC grant beside the base one, and a
    # `dataSync` service without it is refused at startForeground.
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_DATA_SYNC",
    # The recitation player is a foreground service too, of the media type:
    # The native Media3 media service keeps the voice alive with the screen off and puts
    # a media notification in the shade. Same rule — the typed grant is required
    # by Android 14+ beside the base one.
    "android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK",
    # Prayer feature: exact coordinates for the calculation, permission asked
    # only when opening the prayer section (a refusal goes to the city picker).
    # Background location is requested ONLY when the member turns on the
    # explicit travel opt-in. MODIFY_AUDIO_SETTINGS lets the
    # silent-during-prayer mode switch the ringer (with the previous mode saved
    # and restored).
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_BACKGROUND_LOCATION",
    "android.permission.MODIFY_AUDIO_SETTINGS",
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
#   * the default notification channel names the fresh MAX-importance
#     `khatwa_activity_v2` identity, so even a payload without channel_id is a
#     heads-up pop-up rather than landing on Android's generic fallback.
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
    (
        "com.google.firebase.messaging.default_notification_channel_id",
        "value",
        "khatwa_activity_v2",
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
    # Media3's media-button receiver: headset/Bluetooth/system media
    # buttons reach KhatwaPlaybackService even when the process was dead.
    # Exported, as the Media3 background-playback guide declares it; it
    # forwards only MEDIA_BUTTON intents to the session service named by
    # the androidx.media3.session.MediaSessionService intent filter.
    (
        "androidx.media3.session.MediaButtonReceiver",
        '    <receiver android:exported="true" '
        'android:name="androidx.media3.session.MediaButtonReceiver">\n'
        "        <intent-filter>\n"
        '            <action android:name='
        '"android.intent.action.MEDIA_BUTTON" />\n'
        "        </intent-filter>\n"
        "    </receiver>\n",
    ),
    (
        "ScheduledNotificationReceiver",
        '    <receiver android:exported="false" '
        f'android:name="{NOTIFICATIONS_RECEIVER_PACKAGE}'
        '.ScheduledNotificationReceiver" />\n',
    ),
    (
        "PrayerRingerRestoreReceiver",
        '    <receiver android:exported="false" '
        'android:name=".PrayerRingerRestoreReceiver" />\n',
    ),
    (
        "PrayerTimezoneReceiver",
        '    <receiver android:exported="false" '
        'android:name=".PrayerTimezoneReceiver">\n'
        "        <intent-filter>\n"
        '            <action android:name='
        '"android.intent.action.TIMEZONE_CHANGED" />\n'
        '            <action android:name='
        '"android.intent.action.TIME_CHANGED" />\n'
        '            <action android:name='
        '"android.intent.action.DATE_CHANGED" />\n'
        "        </intent-filter>\n"
        "    </receiver>\n",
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


# The QCF download sweeper's foreground service. Declared `dataSync` so Android
# 14+ accepts the typed grant, and unexported because only the app starts it.
# The marker is the class name, so a second run never adds it twice.
MANIFEST_SERVICES = (
    (
        "QcfDownloadService",
        '    <service android:name=".QcfDownloadService"\n'
        '        android:exported="false"\n'
        '        android:foregroundServiceType="dataSync" />\n',
    ),
    # The app's media session and playback: Media3 MediaSessionService with
    # ExoPlayer. Media playback type, exported so system media controls and
    # Samsung's media panel can bind to it.
    (
        "KhatwaPlaybackService",
        '    <service android:name=".KhatwaPlaybackService"\n'
        '        android:exported="true"\n'
        '        android:foregroundServiceType="mediaPlayback">\n'
        '        <intent-filter>\n'
        '            <action android:name="androidx.media3.session.MediaSessionService" />\n'
        '            <action android:name="android.media.browse.MediaBrowserService" />\n'
        "        </intent-filter>\n"
        "    </service>\n",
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

    added_services = []
    for marker, tag in MANIFEST_SERVICES:
        if marker in text:
            continue
        text = re.sub(
            r"(<application\b[^>]*>)",
            lambda match, tag=tag: f"{match.group(1)}\n{tag}",
            text,
            count=1,
        )
        added_services.append(marker)

    # Home-screen widgets: 8 resizable providers (one per design family), the
    # tick receiver and the boot/package/timezone refresh receiver. Insert
    # each missing receiver individually so an upgrade that already carries
    # an older set still gains the current providers.
    snippet = (ROOT / "tool" / "android_assets" / "manifest_widget_receivers.xml").read_text(
        encoding="utf-8"
    )
    missing = []
    for block in re.split(r"(?=    <receiver\b)", snippet):
        name = re.search(r'android:name="\.(\w+)"', block)
        if name and name.group(1) not in text:
            missing.append(block)
    if missing:
        addition = "".join(missing)
        text = re.sub(r"(</application>)", lambda m: addition + m.group(1), text, count=1)
        print(f"patched AndroidManifest.xml ({len(missing)} home-screen widget receivers)")

    # singleTop keeps a notification tap on the existing activity/task.
    def add_activity_attr(match: re.Match) -> str:
        tag = match.group(0)
        if "android:launchMode" in tag:
            return tag
        return tag[:-1] + '\n        android:launchMode="singleTop"' + ">"

    text = re.sub(
        r'<activity[^>]*android:name="\.MainActivity"[^>]*>',
        add_activity_attr,
        text,
        count=1,
    )

    manifest.write_text(text, encoding="utf-8")
    if added_permissions:
        print(f"added permissions: {', '.join(added_permissions)}")
    if added_meta:
        print(f"added meta-data: {', '.join(added_meta)}")
    if added_receivers:
        print(f"added receivers: {', '.join(added_receivers)}")
    if added_services:
        print(f"added services: {', '.join(added_services)}")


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

# MainActivity is the standard FlutterActivity; the native Media3
# MediaSessionService is the foreground media component and needs no special
# activity/base class. The marker identifies a MainActivity this script wrote.
AUDIO_ACTIVITY_BASE = "FlutterActivity"

# The channel between Dart and the sweep's foreground service. It is also how
# this script recognises the generation of MainActivity it writes, so adding it
# does not rewrite a file that already carries it.
DOWNLOAD_CHANNEL = "khatwa/download_service"

MAIN_ACTIVITY_TEMPLATE = '''%PACKAGE%

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        // «إصلاح التشوهات البصرية»: when the member turned the fix on, the
        // marker exists and the engine must start without Impeller. This runs
        // before super.onCreate, which is what builds the engine's flags.
        try {
            val marker = java.io.File(filesDir, "%MARKER%")
            if (marker.exists()) intent?.putExtra("enable-impeller", false)
        } catch (_: Exception) {
            // A marker we cannot read is a fix we do not apply: never let this
            // stop the app from opening.
        }
        super.onCreate(savedInstanceState)
        try { PrayerNativeExtras.onCreate(this, intent) } catch (_: Exception) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PrayerNativeExtras.attach(this, flutterEngine)
        KhatwaPlaybackBridge.attach(this, flutterEngine)
        // The mushaf sweep is Dart's; this channel only starts, updates and
        // stops the foreground service that keeps the process alive and puts
        // the 604 page fonts in the shade. It is deliberately fail-soft.
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "%CHANNEL%",
        )
        QcfDownloadService.channel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    QcfDownloadService.start(
                        this,
                        call.argument<String>("title") ?: "",
                        call.argument<String>("text") ?: "",
                        call.argument<Int>("progress") ?: 0,
                        call.argument<Boolean>("paused") ?: false,
                    )
                    result.success(true)
                }
                "update" -> {
                    result.success(
                        QcfDownloadService.update(
                            call.argument<Int>("progress") ?: 0,
                            call.argument<String>("text"),
                            call.argument<Boolean>("paused") ?: false,
                        ),
                    )
                }
                "stop" -> {
                    QcfDownloadService.stop(this)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Prayer feature: battery exemption, wake lock, vibration and ringer
        // silence/restore. All fail-soft.
        val prayerChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "khatwa/prayer_device",
        )
        prayerChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isIgnoringBatteryOptimizations" -> {
                    try {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "requestIgnoreBatteryOptimizations" -> {
                    try {
                        val intent = Intent(
                            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                            Uri.parse("package:$packageName"),
                        )
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        try {
                            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        } catch (_: Exception) {}
                        result.success(false)
                    }
                }
                "silenceFor" -> {
                    try {
                        val minutes = call.argument<Int>("minutes") ?: 30
                        val vibrate = call.argument<Boolean>("vibrate") ?: false
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val prefs = getSharedPreferences("khatwa_prayer_device", Context.MODE_PRIVATE)
                        if (!prefs.contains("saved_ringer")) {
                            prefs.edit().putInt("saved_ringer", am.ringerMode).apply()
                        }
                        val target = if (vibrate) {
                            AudioManager.RINGER_MODE_VIBRATE
                        } else {
                            AudioManager.RINGER_MODE_SILENT
                        }
                        try {
                            am.ringerMode = target
                            prefs.edit().putInt("set_ringer", target).apply()
                        } catch (_: Exception) {
                            prefs.edit().remove("saved_ringer").remove("set_ringer").apply()
                        }
                        val restore = Intent(this, PrayerRingerRestoreReceiver::class.java)
                        val pending = PendingIntent.getBroadcast(
                            this,
                            4201,
                            restore,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                        )
                        val alarms = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                        val at = System.currentTimeMillis() + minutes * 60_000L
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && alarms.canScheduleExactAlarms()) {
                                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
                            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
                            } else {
                                alarms.setExact(AlarmManager.RTC_WAKEUP, at, pending)
                            }
                        } catch (_: Exception) {
                            alarms.set(AlarmManager.RTC_WAKEUP, at, pending)
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "restoreRinger" -> {
                    restoreRingerNow()
                    result.success(true)
                }
                else -> if (!PrayerNativeExtras.handlePrayerDevice(this, call, result)) {
                    result.notImplemented()
                }
            }
        }

        // Timezone/clock changes: the receiver also enqueues the background
        // refresh; this stream is the immediate path while the app is alive.
        val timezoneChannel = EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "khatwa/prayer_timezone",
        )
        timezoneChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                PrayerTimezoneBridge.sink = events
            }

            override fun onCancel(arguments: Any?) {
                if (PrayerTimezoneBridge.sink != null) PrayerTimezoneBridge.sink = null
            }
        })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        try { PrayerNativeExtras.onNewIntent(this, intent) } catch (_: Exception) {}
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (PrayerNativeExtras.onActivityResult(this, requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        PrayerNativeExtras.onRequestPermissionsResult(this, requestCode, grantResults)
    }

    override fun onDestroy() {
        try { PrayerNativeExtras.onDestroy(this) } catch (_: Exception) {}
        super.onDestroy()
    }

    private fun restoreRingerNow() {
        try {
            val prefs = getSharedPreferences("khatwa_prayer_device", Context.MODE_PRIVATE)
            if (!prefs.contains("saved_ringer")) return
            val saved = prefs.getInt("saved_ringer", AudioManager.RINGER_MODE_NORMAL)
            val set = prefs.getInt("set_ringer", -1)
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            // Restore only if the ringer is still the mode we set: a change the
            // member made during the period (an interruption) is never
            // overwritten.
            if (am != null && set != -1 && am.ringerMode == set) {
                am.ringerMode = saved
            }
            prefs.edit().remove("saved_ringer").remove("set_ringer").apply()
        } catch (_: Exception) {}
    }


}
'''

# The sweep's foreground service, written beside MainActivity in the same
# package. Deliberately tiny: Dart owns the queue and the bytes, Android only
# needs a live process and a notification the member can see in the shade.
# Fail-soft everywhere — a refused `startForegroundService` (Android 12+ refuses
# a background start) must never throw into Dart, because the sweep simply
# continues in-process and resumes on the next launch.
QCF_DOWNLOAD_SERVICE_TEMPLATE = '''%PACKAGE%

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodChannel

/** Keeps the mushaf sweep alive while the member is away from the app. */
class QcfDownloadService : Service() {
    companion object {
        private const val CHANNEL_ID = "khatwa_mushaf_download"
        private const val NOTIFICATION_ID = 4201
        private const val ACTION_PAUSE = "khatwa.qcf.pause"
        private const val ACTION_RESUME = "khatwa.qcf.resume"
        private const val ACTION_CANCEL = "khatwa.qcf.cancel"

        /**
         * The channel back to Dart, handed over by MainActivity when the engine
         * is up. Null while there is no engine (a process the system restarted
         * for the service alone): an action then simply does nothing to the
         * queue, which is the honest answer.
         */
        @Volatile
        var channel: MethodChannel? = null

        @Volatile
        private var instance: QcfDownloadService? = null

        /** Starts (or re-arms) the service and shows the first progress frame. */
        fun start(
            context: Context,
            title: String,
            text: String,
            progress: Int,
            paused: Boolean,
        ) {
            val intent = Intent(context, QcfDownloadService::class.java)
                .putExtra("title", title)
                .putExtra("text", text)
                .putExtra("progress", progress)
                .putExtra("paused", paused)
            try {
                ContextCompat.startForegroundService(context, intent)
            } catch (_: Exception) {
                // Android 12+ refuses a background start. The sweep keeps going
                // in-process, so this is not an error the member should meet.
            }
        }

        /** Moves the notification's bar. Returns whether the service is live. */
        fun update(progress: Int, text: String?, paused: Boolean): Boolean {
            val live = instance ?: return false
            live.show(progress, text, paused)
            return true
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, QcfDownloadService::class.java))
        }
    }

    private var title: String = ""
    private var text: String = ""
    private var progress: Int = 0
    private var paused: Boolean = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        instance = this
        intent?.getStringExtra("title")?.let { if (it.isNotEmpty()) title = it }
        intent?.getStringExtra("text")?.let { if (it.isNotEmpty()) text = it }
        progress = intent?.getIntExtra("progress", progress) ?: progress
        paused = intent?.getBooleanExtra("paused", paused) ?: paused
        // A tap in the shade: answer Dart, then show the new state. Dart owns
        // the queue, so the notification never pretends to have stopped
        // something it cannot see.
        when (intent?.action) {
            ACTION_PAUSE -> {
                paused = true
                notifyDart("pause")
            }
            ACTION_RESUME -> {
                paused = false
                notifyDart("resume")
            }
            ACTION_CANCEL -> {
                notifyDart("cancel")
                stopSelf()
                return START_NOT_STICKY
            }
        }
        show(progress, text, paused)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        instance = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    /** Tells Dart what the member tapped, on the thread the channel needs. */
    private fun notifyDart(method: String) {
        val channel = channel ?: return
        Handler(Looper.getMainLooper()).post {
            try {
                channel.invokeMethod(method, null)
            } catch (_: Exception) {
                // A channel that is gone is an app that is gone.
            }
        }
    }

    /** Opens the app when the notification itself is tapped. */
    private fun contentIntent(): PendingIntent? = try {
        val launch = packageManager.getLaunchIntentForPackage(packageName)
        if (launch == null) {
            null
        } else {
            PendingIntent.getActivity(
                this,
                0,
                launch,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }
    } catch (_: Exception) {
        null
    }

    /** The pending intent behind one action button. */
    private fun action(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, QcfDownloadService::class.java).setAction(action)
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    private fun show(progress: Int, text: String?, paused: Boolean) {
        if (!text.isNullOrEmpty()) this.text = text
        this.progress = progress
        this.paused = paused
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            manager.getNotificationChannel(CHANNEL_ID) == null
        ) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "تحميل القرآن",
                    NotificationManager.IMPORTANCE_LOW,
                ),
            )
        }
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(this.text)
            .setProgress(100, progress.coerceIn(0, 100), false)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(contentIntent())
        if (paused) {
            builder.addAction(
                android.R.drawable.ic_media_play,
                "متابعة",
                action(ACTION_RESUME, 2),
            )
        } else {
            builder.addAction(
                android.R.drawable.ic_media_pause,
                "إيقاف مؤقت",
                action(ACTION_PAUSE, 1),
            )
        }
        builder.addAction(
            android.R.drawable.ic_menu_close_clear_cancel,
            "إلغاء",
            action(ACTION_CANCEL, 3),
        )
        startForeground(NOTIFICATION_ID, builder.build())
    }
}
'''


def _main_activity_file() -> pathlib.Path:
    candidates = sorted(ANDROID.glob("app/src/main/kotlin/**/MainActivity.kt"))
    if not candidates:
        fail("MainActivity.kt not found; cannot wire the display-fix flag")
    return candidates[0]


def _app_package(activity: pathlib.Path) -> str:
    original = activity.read_text(encoding="utf-8")
    match = re.search(r"(?m)^\s*package\s+([\w.]+)", original)
    if match is None:
        fail("MainActivity.kt has no package declaration")
    return match.group(1)


def patch_main_activity() -> None:
    """Rewrite MainActivity so the display-fix marker reaches the engine.

    The generated template is a one-line class, so the file is replaced rather
    than edited, and its package declaration is preserved. Idempotent: a file
    that already mentions the marker **and** the download channel is left alone.
    """
    activity = _main_activity_file()
    original = activity.read_text(encoding="utf-8")
    if (
        DISPLAY_FIX_MARKER in original
        and DOWNLOAD_CHANNEL in original
        and AUDIO_ACTIVITY_BASE in original
        and "khatwa/prayer_device" in original
        and "khatwa/prayer_timezone" in original
        and "PrayerNativeExtras" in original
        and "KhatwaPlaybackBridge" in original
    ):
        print("MainActivity already carries the display-fix flag")
        return
    activity.write_text(
        MAIN_ACTIVITY_TEMPLATE.replace(
            "%PACKAGE%", f"package {_app_package(activity)}"
        ).replace("%MARKER%", DISPLAY_FIX_MARKER).replace("%CHANNEL%", DOWNLOAD_CHANNEL),
        encoding="utf-8",
    )
    print("patched MainActivity.kt (display-fix engine flag + download channel)")


def patch_download_service() -> None:
    """Write the sweep's foreground service beside MainActivity.

    Replaced rather than edited, like MainActivity: the class is ours, it is
    never produced by `flutter create`, and its package must match the activity's.
    """
    activity = _main_activity_file()
    service = activity.parent / "QcfDownloadService.kt"
    service.write_text(
        QCF_DOWNLOAD_SERVICE_TEMPLATE.replace(
            "%PACKAGE%", f"package {_app_package(activity)}"
        ),
        encoding="utf-8",
    )
    print("wrote QcfDownloadService.kt (foreground sweep service)")



PRAYER_TIMEZONE_RECEIVER_TEMPLATE = '''%PACKAGE%

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkManager
import dev.fluttercommunity.workmanager.BackgroundWorker
import dev.fluttercommunity.workmanager.UNIQUE_NAME_KEY
import io.flutter.plugin.common.EventChannel

/// The immediate in-app signal from the timezone receiver to the running Dart
/// engine; null when the app is not alive (the WorkManager task covers that).
object PrayerTimezoneBridge {
    @Volatile
    var sink: EventChannel.EventSink? = null

    fun publish() {
        try {
            sink?.success(true)
        } catch (_: Exception) {}
    }
}

/// Android tells us when the timezone or clock changes (manually, by travel,
/// or at midnight). We notify the running app immediately and enqueue a
/// one-off background task that recalculates the times and reschedules every
/// alarm without waiting for the hourly travel worker or the next app open.
class PrayerTimezoneReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        try {
            PrayerTimezoneBridge.publish()
            try {
                KhatwaWidgetUpdater.updateAll(context)
                KhatwaWidgetUpdater.scheduleNext(context)
                KhatwaWidgetUpdater.scheduleSoon(context)
            } catch (_: Exception) {}
            val data = Data.Builder()
                .putString(BackgroundWorker.DART_TASK_KEY, "khatwa.prayer.timezone")
                .putString(UNIQUE_NAME_KEY, "khatwa-prayer-timezone")
                .build()
            val request = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
                .setInputData(data)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(
                "khatwa-prayer-timezone",
                ExistingWorkPolicy.REPLACE,
                request,
            )
        } catch (_: Exception) {
            // The next app open reschedules the alarms.
        }
    }
}
'''

PRAYER_RINGER_RECEIVER_TEMPLATE = '''%PACKAGE%

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioManager

/// Restores the ringer mode saved by \'silenceFor\' after the silent window.
/// Declared unexported beside MainActivity; written by patch_android_release.py.
class PrayerRingerRestoreReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        try {
            val prefs = context.getSharedPreferences("khatwa_prayer_device", Context.MODE_PRIVATE)
            if (!prefs.contains("saved_ringer")) return
            val saved = prefs.getInt("saved_ringer", AudioManager.RINGER_MODE_NORMAL)
            val set = prefs.getInt("set_ringer", -1)
            val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (am != null && set != -1 && am.ringerMode == set) {
                am.ringerMode = saved
            }
            prefs.edit().remove("saved_ringer").remove("set_ringer").apply()
        } catch (_: Exception) {}
    }
}
'''

def patch_prayer_receiver() -> None:
    """Write the ringer-restore and timezone-change receivers beside MainActivity."""
    activity = _main_activity_file()
    pkg = f"package {_app_package(activity)}"
    target = activity.parent / "PrayerRingerRestoreReceiver.kt"
    target.write_text(
        PRAYER_RINGER_RECEIVER_TEMPLATE.replace("%PACKAGE%", pkg),
        encoding="utf-8",
    )
    timezone = activity.parent / "PrayerTimezoneReceiver.kt"
    timezone.write_text(
        PRAYER_TIMEZONE_RECEIVER_TEMPLATE.replace("%PACKAGE%", pkg),
        encoding="utf-8",
    )
    print(
        "wrote PrayerRingerRestoreReceiver.kt and PrayerTimezoneReceiver.kt "
        "(ringer restore + timezone refresh)"
    )


def patch_prayer_native_assets() -> None:
    """Copy the extra Kotlin, widget layouts/providers, fonts and hero images."""
    activity = _main_activity_file()
    package = f"package {_app_package(activity)}"
    assets = ROOT / "tool" / "android_assets"
    for source in sorted((assets / "kotlin").glob("*.kt")):
        target = activity.parent / source.name
        target.write_text(
            source.read_text(encoding="utf-8").replace("%PACKAGE%", package),
            encoding="utf-8",
        )
    res = ANDROID / "app" / "src" / "main" / "res"
    for area in ("xml", "layout", "drawable", "drawable-nodpi", "font", "values"):
        for source in sorted((assets / "res" / area).glob("*")):
            if source.is_file():
                target_dir = res / area
                target_dir.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, target_dir / source.name)
    # Bundled fonts for the widget's typography (copied from the app's own
    # licence-clear assets; never a network font).
    fonts = res / "font"
    fonts.mkdir(parents=True, exist_ok=True)
    font_map = {
        "plex_regular.ttf": "assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Regular.ttf",
        "plex_bold.ttf": "assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Bold.ttf",
        "amiri_bold.ttf": "assets/fonts/amiri/Amiri-Bold.ttf",
    }
    for name, rel in font_map.items():
        source = ROOT / rel
        if source.exists():
            shutil.copyfile(source, fonts / name)
    # Time-of-day imagery behind the image grid widget.
    nodpi = res / "drawable-nodpi"
    nodpi.mkdir(parents=True, exist_ok=True)
    for hero in ("dawn", "day", "sunset", "night"):
        source = ROOT / "assets" / "prayer" / f"hero_{hero}.jpg"
        if source.exists():
            shutil.copyfile(source, nodpi / f"hero_{hero}.jpg")
    print("wrote native prayer extras + 8 widget providers/layouts")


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
# The content filter matters: without it Gradle asks the bucket about *every*
# dependency (hundreds of 404s), and — worse — everything that is not the
# engine still resolves from Maven Central itself, whose 429 on a shared
# runner IP is what actually hung the 32-bit build for 18 minutes on
# 2026-12-19 (six full-build retries, each with eight internal Gradle
# retries). So the bucket serves `io.flutter` only, and Google's own mirror
# of Maven Central (same artifacts, same checksums, no shared-IP throttle)
# serves everything else, with Central itself last as the fallback.
ENGINE_MAVEN = (
    "maven {\n"
    '            url = uri("https://storage.googleapis.com/download.flutter.io")\n'
    '            content { includeGroup("io.flutter") }\n'
    "        }"
)
CENTRAL_MIRROR_MAVEN = (
    "maven {\n"
    "            url = uri("
    '"https://maven-central.storage-download.googleapis.com/maven2")\n'
    '            content { excludeGroup("io.flutter") }\n'
    "        }"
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
    _pin_repository_first(
        (
            ("build.gradle.kts", r"allprojects\s*\{"),
            ("build.gradle.kts", r"subprojects\s*\{"),
            ("settings.gradle.kts", r"dependencyResolutionManagement\s*\{"),
        ),
        ENGINE_MAVEN,
        "download.flutter.io",
        "Flutter's engine bucket",
    )


def _pin_repository_first(candidates, declaration, marker, label) -> None:
    """Insert `declaration` first in the first matching repositories block."""
    for name, block_pattern in candidates:
        path = ANDROID / name
        if not path.exists():
            continue
        text = path.read_text(encoding="utf-8")
        if marker in text:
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
            text[:insert_at] + f"\n{indent}{declaration}" + text[insert_at:],
            encoding="utf-8",
        )
        print(f"pinned {label} first in {name} ({block_pattern})")
        return
    fail(
        f"no repositories block to pin {label} in — the Flutter Gradle "
        "template changed; see docs/OTA.md (the engine repository)."
    )


def patch_central_mirror() -> None:
    """Resolve Maven Central through Google's mirror, everywhere Gradle looks.

    The engine bucket alone never fixed the 32-bit build: every non-engine
    artifact (Kotlin, Firebase, plugin dependencies) still came from
    `repo.maven.apache.org`, which answers `429` to a shared runner IP for
    minutes at a time — six full-build retries turned that into an
    18-minute hang (2026-12-19). Google's GCS mirror of Central serves the
    identical artifacts without the throttle, so it is declared ahead of
    `mavenCentral()` in both places Gradle resolves from:

    * the project repositories (`allprojects` / dependency-resolution
      management), for app and plugin-module dependencies;
    * `pluginManagement` in `settings.gradle.kts`, for the Gradle plugins
      themselves — the half the engine-bucket patch never reached.

    `io.flutter` is excluded from the mirror: the engine's source stays
    exactly what it was (bucket for the plain 32-bit build, the patcher's
    own path for the OTA host), so this cannot change the host binary.
    """
    _pin_repository_first(
        (
            ("build.gradle.kts", r"allprojects\s*\{"),
            ("build.gradle.kts", r"subprojects\s*\{"),
            ("settings.gradle.kts", r"dependencyResolutionManagement\s*\{"),
        ),
        CENTRAL_MIRROR_MAVEN,
        "maven-central.storage-download.googleapis.com",
        "Google's Maven Central mirror",
    )
    # pluginManagement is best-effort: a template without it resolves plugins
    # from the defaults, and failing the release over its absence would trade
    # a throttle for a hard stop.
    settings = ANDROID / "settings.gradle.kts"
    if settings.exists():
        text = settings.read_text(encoding="utf-8")
        if "maven-central.storage-download.googleapis.com" not in text:
            block = re.search(r"(?m)^pluginManagement\s*\{", text)
            repositories = (
                re.search(r"\n([ \t]*)repositories\s*\{", text[block.end() :])
                if block
                else None
            )
            if block and repositories:
                indent = f"{repositories.group(1)}    "
                insert_at = block.end() + repositories.end()
                settings.write_text(
                    text[:insert_at]
                    + f"\n{indent}{CENTRAL_MIRROR_MAVEN}"
                    + text[insert_at:],
                    encoding="utf-8",
                )
                print("pinned Google's Maven Central mirror in pluginManagement")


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
        patch_central_mirror()
        patch_engine_repository()
        return
    if not args.skip_keystore:
        write_keystore_and_properties()
    patch_central_mirror()
    patch_gradle()
    patch_manifest()
    patch_main_activity()
    patch_download_service()
    patch_prayer_receiver()
    patch_prayer_native_assets()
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
