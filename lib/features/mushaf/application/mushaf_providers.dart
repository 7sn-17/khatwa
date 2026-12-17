import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'mushaf_providers.g.dart';

/// How the reader turns pages, persisted on the device.
///
/// Device-local by design: never synced to the server, never asked about with a
/// dialog, restored on launch. It changes the paging direction only — the page
/// order, the zoom and the printed page itself are untouched.
@Riverpod(keepAlive: true)
class ReadingDirectionController extends _$ReadingDirectionController {
  /// Shared-preferences key holding `down` / `right` / `left`.
  static const String key = 'mushaf_reading_direction_v1';

  @override
  ReadingDirection build() => ReadingDirection.fromStorage(
    ref.watch(sharedPreferencesProvider).getString(key),
  );

  /// Persists [direction]; it takes effect the next time the reader opens.
  Future<void> set(ReadingDirection direction) async {
    state = direction;
    await ref
        .read(sharedPreferencesProvider)
        .setString(key, direction.storageKey);
  }
}
