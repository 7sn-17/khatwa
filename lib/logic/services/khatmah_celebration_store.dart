import 'package:shared_preferences/shared_preferences.dart';

/// The device's own memory of the khatmah rounds it has already
/// celebrated, one round per group.
///
/// The durable record of a finished khatmah is the server's own
/// `khatmah_finished` notification; the celebration is a per-device
/// nicety, so it is remembered here and never written to the server.
class KhatmahCelebrationStore {
  /// Creates a store over the app's preferences.
  KhatmahCelebrationStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _keyPrefix = 'celebrated_khatmah_round_v1_';

  /// The last round this device celebrated in [groupId], or null when it
  /// has never celebrated one there.
  int? readCelebratedRound(String groupId) =>
      _preferences.getInt('$_keyPrefix$groupId');

  /// Records [round] as the round this device last celebrated in
  /// [groupId].
  Future<void> writeCelebratedRound(String groupId, int round) =>
      _preferences.setInt('$_keyPrefix$groupId', round);
}
