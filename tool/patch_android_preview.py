#!/usr/bin/env python3
"""Prepare the generated `android/` project for a **preview** APK.

`android/` is **not committed**. Like the production release build, a preview
workflow generates it with `flutter create` from the same template, then runs
this script to make the **minimum** preview-only edits:

  * a distinct `applicationId`, so the preview is a separate app that installs
    *beside* Khatwa and never replaces or updates `com.hasan.khatwa`;
  * a distinct launcher label;
  * the `minSdk` / `compileSdk` the current plugin set needs to build at all
    (the same floor `patch_android_release.py` uses);
  * core-library desugaring, which `flutter_local_notifications` requires even
    for a debug build (`checkDebugAarMetadata`).

The identity is **supplied by the caller**, so one script serves every preview:
set `PREVIEW_APPLICATION_ID` and `PREVIEW_LABEL` in the workflow's environment
(the Azkar Lab preview and the Adhkar preview both do). A missing value fails
loudly rather than producing an APK that could collide with the real app.

It deliberately does **not** touch production signing, the Google Services /
Firebase plugin, the OAuth deep link, notifications, the release keystore or the
production `applicationId`. A preview is a build signed with Gradle's own debug
key, and it initialises no production service. Production signing and publishing
stay entirely inside `ci.yml`.

Because this only ever edits the throwaway `android/` folder generated for one
preview build, it cannot change the production build, which generates and
patches its own copy.
"""

from __future__ import annotations

import os
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"

PRODUCTION_APPLICATION_ID = "com.hasan.khatwa"

MIN_SDK = "24"
COMPILE_SDK = "37"

# `flutter_local_notifications` fails `checkDebugAarMetadata` unless the app
# enables core-library desugaring; the version matches the release patch.
DESUGAR_JDK_LIBS_VERSION = "2.1.5"


def preview_identity() -> tuple[str, str]:
    """The preview's `applicationId` and label, from the caller's environment."""
    application_id = os.environ.get("PREVIEW_APPLICATION_ID", "").strip()
    label = os.environ.get("PREVIEW_LABEL", "").strip()
    if not application_id or not label:
        print(
            "::error::set PREVIEW_APPLICATION_ID and PREVIEW_LABEL in the "
            "environment before running this script"
        )
        sys.exit(1)
    if application_id == PRODUCTION_APPLICATION_ID:
        print(
            "::error::a preview must not reuse the production applicationId "
            f"({PRODUCTION_APPLICATION_ID})"
        )
        sys.exit(1)
    return application_id, label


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


def patch_gradle(application_id: str) -> None:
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
            f'applicationId = "{application_id}"',
            text,
            count=1,
        )
    else:
        text = re.sub(
            r'applicationId\s+"[^"]*"',
            f'applicationId "{application_id}"',
            text,
            count=1,
        )

    # --- core-library desugaring (flutter_local_notifications requires it) --
    text = patch_desugaring(gradle, text)

    # --- prove every edit landed -------------------------------------------
    if application_id not in text:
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
    if "desugar_jdk_libs" not in text:
        fail("could not enable core-library desugaring for the preview build")

    gradle.write_text(text, encoding="utf-8")
    print(
        f"patched {gradle.name}: "
        f"applicationId={application_id}, "
        f"minSdk={MIN_SDK}, compileSdk={COMPILE_SDK}"
    )


def patch_manifest(label: str) -> None:
    manifest = ANDROID / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest.exists():
        fail("AndroidManifest.xml not found")
    text = manifest.read_text(encoding="utf-8")

    if f'android:label="{label}"' not in text:
        # The Flutter template's first `android:label` is the <application> one;
        # the activity carries none.
        text, count = re.subn(
            r'android:label="[^"]*"',
            f'android:label="{label}"',
            text,
            count=1,
        )
        if count == 0:
            fail("could not set the preview app label in the manifest")

    if f'android:label="{label}"' not in text:
        fail("the preview label is not in the manifest")

    manifest.write_text(text, encoding="utf-8")
    print(f"patched AndroidManifest.xml: label={label}")


def patch_desugaring(gradle: pathlib.Path, text: str) -> str:
    """Enable core-library desugaring for `flutter_local_notifications`.

    Handles the Kotlin DSL and the Groovy file, does nothing when a setting is
    already present, and appends a `dependencies { }` block when the template
    has none. Kept in step with `patch_android_release.py`'s version, which is
    the same requirement for the production build.
    """
    kotlin_dsl = gradle.suffix == ".kts"

    if kotlin_dsl:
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
            text = _insert_before_block_close(
                text, r"(?m)^android\s*\{", new_block
            )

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


def _insert_before_block_close(text: str, block: str, line: str) -> str:
    """Insert `line` just before the first matched block's closing brace.

    `block` matches the block's opening line and its `{`; the closing brace is
    found by brace depth. An unmatched or unbalanced block fails loudly rather
    than producing a half-patched Gradle file.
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


def main() -> None:
    application_id, label = preview_identity()

    if not ANDROID.exists():
        fail("android/ does not exist; run `flutter create` first")

    patch_gradle(application_id)
    patch_manifest(label)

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
