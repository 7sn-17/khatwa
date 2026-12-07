#!/usr/bin/env python3
"""Prepare the generated `android/` project for a signed release build.

The `android/` platform folder is not committed; the release workflow generates
it with `flutter create`, then runs this script to:

  * raise minSdk to 24 (needed by firebase_messaging and modern plugins),
  * wire a `release` signingConfig that reads `android/key.properties`,
  * register the Google OAuth deep link and the Arabic app label,
  * write `key.properties` and decode the upload keystore from a secret.

All inputs come from environment variables; nothing secret is printed.
"""

from __future__ import annotations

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

    if gradle.suffix == ".kts":
        if "signingConfigs" not in text:
            block = (
                "    val keystoreProperties = java.util.Properties()\n"
                '    val keystorePropertiesFile = rootProject.file("key.properties")\n'
                "    if (keystorePropertiesFile.exists()) {\n"
                "        keystoreProperties.load(\n"
                "            java.io.FileInputStream(keystorePropertiesFile),\n"
                "        )\n"
                "    }\n"
                "    signingConfigs {\n"
                '        create("release") {\n'
                '            keyAlias = keystoreProperties["keyAlias"] as String\n'
                '            keyPassword = keystoreProperties["keyPassword"] as String\n'
                '            storeFile = file(keystoreProperties["storeFile"] as String)\n'
                '            storePassword =\n                keystoreProperties["storePassword"] as String\n'
                "        }\n"
                "    }\n"
            )
            index = text.find("android {")
            if index < 0:
                fail("android { block not found in build.gradle.kts")
            insert_at = text.find("\n", text.find("{", index)) + 1
            text = text[:insert_at] + block + text[insert_at:]
        text = text.replace(
            'signingConfig = signingConfigs.getByName("debug")',
            'signingConfig = signingConfigs.getByName("release")',
        )
        if 'getByName("release")' not in text:
            text = re.sub(
                r"(buildTypes\s*\{[\s\S]*?release\s*\{)",
                r'\1\n            signingConfig = signingConfigs.getByName("release")',
                text,
                count=1,
            )
    else:
        if "signingConfigs" not in text:
            block = (
                "    signingConfigs {\n"
                "        release {\n"
                "            keyAlias keystoreProperties['keyAlias']\n"
                "            keyPassword keystoreProperties['keyPassword']\n"
                "            storeFile file(keystoreProperties['storeFile'])\n"
                "            storePassword keystoreProperties['storePassword']\n"
                "        }\n"
                "    }\n"
            )
            header = (
                "def keystoreProperties = new Properties()\n"
                "def keystorePropertiesFile = rootProject.file('key.properties')\n"
                "if (keystorePropertiesFile.exists()) {\n"
                "    keystoreProperties.load("
                "new FileInputStream(keystorePropertiesFile))\n"
                "}\n\n"
            )
            text = header + text
            index = text.find("android {")
            insert_at = text.find("\n", text.find("{", index)) + 1
            text = text[:insert_at] + block + text[insert_at:]
        text = text.replace(
            "signingConfig signingConfigs.debug",
            "signingConfig signingConfigs.release",
        )

    gradle.write_text(text, encoding="utf-8")
    print(f"patched {gradle.name} (minSdk + release signing)")


def patch_manifest() -> None:
    manifest = ANDROID / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest.exists():
        fail("AndroidManifest.xml not found")
    text = manifest.read_text(encoding="utf-8")
    if 'android:scheme="com.hasan.khatwa"' in text:
        print("manifest already patched")
        return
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
        r"(\s*)</activity>", lambda match: link + match.group(0), text, count=1
    )
    text = text.replace('android:label="khatwa"', 'android:label="خطوة"')
    manifest.write_text(text, encoding="utf-8")
    print("patched AndroidManifest.xml (deep link + label)")


def main() -> None:
    if not ANDROID.exists():
        fail("android/ does not exist; run `flutter create` first")
    write_keystore_and_properties()
    patch_gradle()
    patch_manifest()
    print("android release configuration ready")


if __name__ == "__main__":
    main()