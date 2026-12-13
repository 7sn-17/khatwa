import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'display_fix_marker.g.dart';

/// The file whose **existence** is the «إصلاح التشوهات البصرية» setting.
///
/// A file, and not a preference, because two processes read it: the Dart app
/// writes it here, and Android's `MainActivity` reads it **before the Flutter
/// engine is created** — the only moment Impeller can still be switched off
/// (see `tool/patch_android_release.py`). The launcher cannot read Flutter's
/// preferences, so the setting has to live somewhere it can see.
///
/// The path is the app's support directory, which on Android is
/// `Context.getFilesDir()` — exactly the `filesDir` Kotlin reads. Both sides
/// name the same file, and [displayFixMarkerName] is the one place that name
/// is written.
///
/// Resolved during startup and overridden in `main()`, exactly like the mushaf
/// pages, so the switch can be drawn from a synchronous read on the first
/// frame instead of flickering from “off” to “on”.
@Riverpod(keepAlive: true)
File displayFixMarker(Ref ref) =>
    throw UnimplementedError('Override in main()');

/// The marker's file name. `MainActivity` looks for exactly this name.
const String displayFixMarkerName = 'display_fix.marker';

/// Resolves the marker file for the startup holder.
///
/// Never throws: if the platform cannot hand out its support directory the
/// setting simply cannot be persisted, and that must not stop the app from
/// starting. The fallback mirrors the mushaf's, so a degraded start still has
/// one consistent directory for its own files.
Future<File> resolveDisplayFixMarker() async {
  try {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/$displayFixMarkerName');
  } on Object {
    return File('${Directory.systemTemp.path}/$displayFixMarkerName');
  }
}
