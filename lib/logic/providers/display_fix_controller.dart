import 'package:khatwa/core/storage/display_fix_marker.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'display_fix_controller.g.dart';

/// Whether «إصلاح التشوهات البصرية» is on.
///
/// The setting **is** the marker file — one source of truth, read here and by
/// Android's `MainActivity` before the engine starts — so the switch can never
/// disagree with what the launcher actually did. There is no second copy in
/// shared preferences to drift from it.
///
/// Turning it on or off rewrites the file and takes effect on the **next**
/// launch: Impeller is chosen once, when the engine is created, and cannot be
/// swapped under a running app. That is why the row says so.
///
/// On by request only. Most devices render correctly, and Impeller is the
/// renderer we want them on; this switch exists for the ones where it glitches.
@riverpod
class DisplayFix extends _$DisplayFix {
  @override
  bool build() {
    try {
      return ref.watch(displayFixMarkerProvider).existsSync();
    } on Object {
      // A marker that cannot be read is a marker that is not there.
      return false;
    }
  }

  /// Records [enabled] for the next launch.
  ///
  /// Returns whether the setting was written. A storage failure leaves the
  /// state untouched and reports `false`, so the switch never claims a change
  /// the next launch will not see.
  Future<bool> set(bool enabled) async {
    final marker = ref.read(displayFixMarkerProvider);
    try {
      if (enabled) {
        await marker.create(recursive: true);
      } else if (await marker.exists()) {
        await marker.delete();
      }
    } on Object {
      return false;
    }
    state = enabled;
    return true;
  }
}
