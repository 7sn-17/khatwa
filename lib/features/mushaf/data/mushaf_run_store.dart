import 'package:shared_preferences/shared_preferences.dart';

/// This device's high-water mark for one wird run, as a **hint**.
///
/// Nothing here is authoritative. The wird's origin comes from the server
/// (`daily_assignments.start_pointer` + 1, carried on the assignment as
/// `startPage`), and the server owns completion. This store only lets a member
/// who closed the reader mid-wird continue where they stopped **on the same
/// device**, instead of starting the run over.
///
/// A new device simply has no entry, so it reads the wird from its true start.
/// That is deliberate: it is what keeps the fix from being device-only, and it
/// is why a hint can never complete a wird by itself — a seeded run still has
/// to be read.
///
/// The key carries the **day**, so yesterday's mark can never seed today's
/// wird: a stale entry is unreachable rather than merely ignored.
class MushafRunStore {
  /// Creates the store over the app's preferences.
  MushafRunStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _prefix = 'mushaf_run_';

  /// The last page read in [groupId]'s wird on [day], or null when this device
  /// has no record of reading it today.
  int? read({required String groupId, required String day}) =>
      _preferences.getInt(_key(groupId, day));

  /// Records that [page] was really read. It never moves backwards.
  Future<void> write({
    required String groupId,
    required String day,
    required int page,
  }) async {
    final current = read(groupId: groupId, day: day);
    if (current != null && current >= page) return;
    await _preferences.setInt(_key(groupId, day), page);
  }

  /// Forgets the run — the day is done, so nothing should seed it again.
  Future<void> forget({required String groupId, required String day}) =>
      _preferences.remove(_key(groupId, day));

  String _key(String groupId, String day) => '$_prefix$groupId|$day';
}
