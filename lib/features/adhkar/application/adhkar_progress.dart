import 'package:flutter/foundation.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/adhkar/data/adhkar_progress_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'adhkar_progress.g.dart';

/// The Adhkar progress service shared by the reading screen and the Today card.
///
/// Reads are synchronous off the app's already-loaded SharedPreferences;
/// every save notifies listeners so the Today card updates at once.
class AdhkarProgressService extends ChangeNotifier {
  /// Creates the service over an [AdhkarProgressStore].
  AdhkarProgressService(this._store);

  final AdhkarProgressStore _store;

  /// The saved progress for [day] and [category].
  AdhkarCategoryProgress progressFor(DateTime day, String category) =>
      _store.load(day, category);

  /// Persists one category's counts for [day] and notifies listeners.
  Future<void> saveProgress({
    required DateTime day,
    required String category,
    required Map<String, int> counts,
    required int completedCount,
    required int totalCount,
  }) async {
    await _store.save(
      day: day,
      category: category,
      counts: counts,
      completedCount: completedCount,
      totalCount: totalCount,
    );
    notifyListeners();
  }
}

/// The app-wide Adhkar progress service, kept alive for the process.
@Riverpod(keepAlive: true)
AdhkarProgressService adhkarProgress(Ref ref) {
  final service = AdhkarProgressService(
    AdhkarProgressStore(ref.watch(sharedPreferencesProvider)),
  );
  ref.onDispose(service.dispose);
  return service;
}
