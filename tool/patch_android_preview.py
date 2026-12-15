#!/usr/bin/env python3
"""Prepare the generated `android/` project for the Azkar Lab preview APK.

`android/` is **not committed**. Like the production release build, the preview
workflow generates it with `flutter create` from the same template, then runs
this script to make the **minimum** preview-only edits:

  * a distinct `applicationId` (`com.hasan.khatwa.azkarlab`), so the preview is
    a separate app that installs *beside* Khatwa and never replaces or updates
    `com.hasan.khatwa`;
  * a distinct launcher label (`Azkar Lab Preview`);
  * the `minSdk` / `compileSdk` the current plugin set needs to build at all
    (the same floor `patch_android_release.py` uses).

It deliberately does **not** touch production signing, the Google Services /
Firebase plugin, the OAuth deep link, notifications, the release keystore or the
production `applicationId`. The preview is a debug build signed with Gradle's
own debug key, and it initialises no production service. Production signing and
publishing stay entirely inside `ci.yml`.

Because this only ever edits the throwaway `android/` folder generated for this
one preview build, it cannot change the production build, which generates and
patches its own copy.
"""

from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"

PRODUCTION_APPLICATION_ID = "com.hasan.khatwa"
PREVIEW_APPLICATION_ID = "com.hasan.khatwa.azkarlab"
PREVIEW_LABEL = "Azkar Lab Preview"
MIN_SDK = "24"
COMPILE_SDK = "37"


def fail(message: str) -> None:
    print(f"::error::{message}")
    for name in ("app/build.gradle.kts", "app/build.gradle"):
        path = ANDROID / name
        if path.exists():
            print(f"----- {name} -----")
            print(path.read_text(encoding="utf-8"))
    sys.exit(1)


def gradle_file() -> pathlib.Path:
    for name in ("app/build.gradle.kts", "app/build.gradle"):
        path = ANDROID / name
        if path.exists():
            return path
    fail("no app/build.gradle(.kts) found; run `flutter create` first")
    raise AssertionError("unreachable")


def patch_gradle() -> None:
    gradle = gradle_file()
    text = gradle.read_text(encoding="utf-8")
    kotlin_dsl = gradle.suffix == ".kts"

    # --- SDK floors (same as the release patch; required to build) ---------
    text = re.sub(
        r"compileSdk\s*=\s*flutter\.compileSdkVersion",
        f"compileSdk = {COMPILE_SDK}",
        text,
    )
    text = re.sub(
        r"compileSdkVersion\s+flutter\.compileSdkVersion",
        f"compileSdkVersion {COMPILE_SDK}",
        text,
    )
    text = re.sub(
        r"minSdk\s*=\s*flutter\.minSdkVersion",
        f"minSdk = {MIN_SDK}",
        text,
    )
    text = re.sub(
        r"minSdkVersion\s+flutter\.minSdkVersion",
        f"minSdkVersion {MIN_SDK}",
        text,
    )
    # Fallback for a template that pins a literal instead of `flutter.*`.
    if "flutter.compileSdkVersion" not in text:
        text = re.sub(
            r"compileSdk\s*=\s*\d+",
            f"compileSdk = {COMPILE_SDK}",
            text,
            count=1,
        )
        text = re.sub(
            r"compileSdkVersion\s+\d+",
            f"compileSdkVersion {COMPILE_SDK}",
            text,
            count=1,
        )
    if "flutter.minSdkVersion" not in text:
        text = re.sub(
            r"minSdk\s*=\s*\d+",
            f"minSdk = {MIN_SDK}",
            text,
            count=1,
        )
        text = re.sub(
            r"minSdkVersion\s+\d+",
            f"minSdkVersion {MIN_SDK}",
            text,
            count=1,
        )

    # --- the one identity change -------------------------------------------
    if kotlin_dsl:
        text = re.sub(
            r'applicationId\s*=\s*"[^"]*"',
            f'applicationId = "{PREVIEW_APPLICATION_ID}"',
            text,
            count=1,
        )
    else:
        text = re.sub(
            r'applicationId\s+"[^"]*"',
            f'applicationId "{PREVIEW_APPLICATION_ID}"',
            text,
            count=1,
        )

    # --- prove every edit landed -------------------------------------------
    if PREVIEW_APPLICATION_ID not in text:
        fail("could not set the preview applicationId in the Gradle file")
    if (
        f"compileSdk = {COMPILE_SDK}" not in text
        and f"compileSdkVersion {COMPILE_SDK}" not in text
    ):
        fail("could not raise compileSdk for the preview build")
    if (
        f"minSdk = {MIN_SDK}" not in text
        and f"minSdkVersion {MIN_SDK}" not in text
    ):
        fail("could not raise minSdk for the preview build")

    gradle.write_text(text, encoding="utf-8")
    print(
        f"patched {gradle.name}: "
        f"applicationId={PREVIEW_APPLICATION_ID}, "
        f"minSdk={MIN_SDK}, compileSdk={COMPILE_SDK}"
    )


def patch_manifest() -> None:
    manifest = ANDROID / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest.exists():
        fail("AndroidManifest.xml not found")
    text = manifest.read_text(encoding="utf-8")

    if f'android:label="{PREVIEW_LABEL}"' not in text:
        # The Flutter template's first `android:label` is the <application> one;
        # the activity carries none.
        text, count = re.subn(
            r'android:label="[^"]*"',
            f'android:label="{PREVIEW_LABEL}"',
            text,
            count=1,
        )
        if count == 0:
            fail("could not set the preview app label in the manifest")

    if f'android:label="{PREVIEW_LABEL}"' not in text:
        fail("the preview label is not in the manifest")

    manifest.write_text(text, encoding="utf-8")
    print(f"patched AndroidManifest.xml: label={PREVIEW_LABEL}")


def main() -> None:
    if not ANDROID.exists():
        fail("android/ does not exist; run `flutter create` first")

    patch_gradle()
    patch_manifest()

    # Final build-time guard: the preview must never reuse the production id.
    text = gradle_file().read_text(encoding="utf-8")
    if (
        f'applicationId = "{PRODUCTION_APPLICATION_ID}"' in text
        or f'applicationId "{PRODUCTION_APPLICATION_ID}"' in text
    ):
        fail("the preview still uses the production applicationId")

    print("preview android configuration ready")


if __name__ == "__main__":
    main()