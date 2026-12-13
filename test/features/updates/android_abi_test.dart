import 'dart:ffi';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/domain/android_abi.dart';

/// The architecture decides which APK a phone is offered, and whether it can
/// take an OTA patch at all — so the mapping from the Dart VM's own ABI to the
/// key the release publishes under is held down here.
void main() {
  test('maps each Android ABI to the key the release publishes', () {
    expect(AndroidAbi.fromAbi(Abi.androidArm64), AndroidAbi.arm64);
    expect(AndroidAbi.fromAbi(Abi.androidArm), AndroidAbi.arm32);
    expect(AndroidAbi.fromAbi(Abi.androidX64), AndroidAbi.x64);
    expect(AndroidAbi.fromAbi(Abi.androidIa32), AndroidAbi.x86);
  });

  test('a non-Android VM is unknown, never a guess', () {
    // The test host is a desktop VM; it must not be mistaken for a phone.
    expect(AndroidAbi.fromAbi(Abi.linuxX64), AndroidAbi.unknown);
    expect(AndroidAbi.fromAbi(Abi.macOSArm64), AndroidAbi.unknown);
    expect(AndroidAbi.unknown.catalogKey, isEmpty);
  });

  test('64-bit and 32-bit are told apart, which is the whole point', () {
    expect(AndroidAbi.arm64.catalogKey, 'arm64-v8a');
    expect(AndroidAbi.arm32.catalogKey, 'armeabi-v7a');
    expect(AndroidAbi.arm64.is64Bit, isTrue);
    expect(AndroidAbi.arm32.is64Bit, isFalse);
    expect(AndroidAbi.x64.is64Bit, isTrue);
    expect(AndroidAbi.x86.is64Bit, isFalse);
  });

  test('reading the running process never throws', () {
    // Total by construction: every ABI it does not name falls to unknown.
    expect(AndroidAbi.current(), isA<AndroidAbi>());
  });
}
