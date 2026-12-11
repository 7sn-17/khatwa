import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/logic/services/khatmah_celebration_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'khatmah_celebration_provider.g.dart';

/// The device-local store of celebrated khatmah rounds.
///
/// Kept alive like [`sharedPreferences`] under it: the group screen reads
/// it outside a build to decide whether a finished round is new on this
/// device, and the memory must survive screen rebuilds.
@Riverpod(keepAlive: true)
KhatmahCelebrationStore khatmahCelebrationStore(Ref ref) =>
    KhatmahCelebrationStore(ref.watch(sharedPreferencesProvider));
