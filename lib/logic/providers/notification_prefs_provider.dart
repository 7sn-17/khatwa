import 'package:khatwa/logic/providers/notification_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'notification_prefs_provider.g.dart';

/// The member's notification switches, by kind.
///
/// A `Map<String, bool>` on purpose: the screen shows the five kinds in the
/// design's own order, so the server's row order is not its business, and the
/// UI layer never has to name a `data/` model to read a switch.
///
/// Auto-dispose: the screen reads them when it opens, so it shows the server's
/// truth rather than a list that has been sitting in memory.
@riverpod
class NotificationPrefs extends _$NotificationPrefs {
  @override
  Future<Map<String, bool>> build() async {
    final rows = await ref.watch(notificationRepositoryProvider).fetchPrefs();
    return <String, bool>{for (final row in rows) row.kind: row.enabled};
  }

  /// Turns one switch on or off.
  ///
  /// The toggle moves at once and **rolls back** if the server refuses, so the
  /// screen never shows a state the server did not accept; the caller is told
  /// which way it went and says one clean sentence when it failed. Nothing is
  /// claimed before the answer arrives.
  Future<bool> setKind(String kind, bool enabled) async {
    final previous = state.value ?? const <String, bool>{};
    state = AsyncData<Map<String, bool>>(<String, bool>{
      ...previous,
      kind: enabled,
    });
    try {
      final stored = await ref
          .read(notificationRepositoryProvider)
          .setPref(kind, enabled);
      // The server is the authority: show what it actually stored.
      state = AsyncData<Map<String, bool>>(<String, bool>{
        ...previous,
        kind: stored,
      });
      return true;
    } on Object {
      state = AsyncData<Map<String, bool>>(previous);
      return false;
    }
  }
}
