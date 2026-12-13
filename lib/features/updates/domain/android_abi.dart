import 'dart:ffi';

/// The CPU architecture the running APK carries native code for.
///
/// One APK serves one architecture, and Android only installs an APK whose
/// native libraries include the device's own — so the release now publishes one
/// APK per architecture and the updater has to pick the one that is really for
/// this device. This enum *is* that choice: the running process's ABI
/// ([current]), mapped to the key the release assets and the update catalog
/// use.
///
/// `flutter_patcher` hosts are **arm64-v8a only** — the patcher builds a single
/// ABI and its patch files are named after it — so [arm64] is also the only
/// architecture that can ever receive an OTA patch. That is a fact about the
/// patcher, not a policy; nothing else is inferred from the ABI here.
enum AndroidAbi {
  /// `arm64-v8a` — 64-bit ARM. The OTA patch host.
  arm64('arm64-v8a', is64Bit: true),

  /// `armeabi-v7a` — 32-bit ARM, for older devices.
  arm32('armeabi-v7a', is64Bit: false),

  /// `x86_64` — 64-bit Intel (emulators).
  x64('x86_64', is64Bit: true),

  /// `x86` — 32-bit Intel (emulators).
  x86('x86', is64Bit: false),

  /// An architecture this app does not publish for — a desktop Dart VM in
  /// tests, or a newer Android ABI. It counts as 64-bit for URL selection
  /// (the generic URL is the 64-bit build) and is never a patch host.
  unknown('', is64Bit: true);

  const AndroidAbi(this.catalogKey, {required this.is64Bit});

  /// The key this architecture is published under (`arm64-v8a`).
  final String catalogKey;

  /// Whether this is a 64-bit architecture.
  final bool is64Bit;

  /// The architecture the running process was built for.
  static AndroidAbi current() => fromAbi(Abi.current());

  /// Maps a `dart:ffi` [abi] onto the Android architecture it names.
  ///
  /// Every ABI is matched explicitly by name and everything else — including
  /// ABIs a future Dart adds — falls to [unknown], so this can never throw.
  static AndroidAbi fromAbi(Abi abi) => switch (abi) {
    Abi.androidArm64 => AndroidAbi.arm64,
    Abi.androidArm => AndroidAbi.arm32,
    Abi.androidX64 => AndroidAbi.x64,
    Abi.androidIa32 => AndroidAbi.x86,
    _ => AndroidAbi.unknown,
  };
}
