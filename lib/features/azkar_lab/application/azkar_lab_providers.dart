/// The Azkar Lab's state, behind Riverpod so the module matches the app it will
/// one day join — but entirely local, with no dependency on any production
/// provider, backend or credential.
///
/// The one seam a future integration moves is the repository provider; point
/// it at verified content (or a backend) and everything follows.
library;

import 'package:khatwa/features/azkar_lab/data/azkar_repository.dart';
import 'package:khatwa/features/azkar_lab/data/demo_azkar_repository.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_validation.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'azkar_lab_providers.g.dart';

/// The content source the lab reads from.
///
/// Defaults to the local, in-memory demo repository. Overriding it in a
/// `ProviderScope` is how a test proves the module against another source
/// without touching the rest of the module.
@Riverpod(keepAlive: true)
AzkarRepository azkarRepository(Ref ref) => InMemoryAzkarRepository();

/// Every entry in the collection.
@riverpod
Future<List<Zikr>> azkarRecords(Ref ref) =>
    ref.watch(azkarRepositoryProvider).all();

/// The category the demo is filtered to, or null for "all".
@riverpod
class SelectedAzkarCategory extends _$SelectedAzkarCategory {
  @override
  AzkarCategory? build() => null;

  /// Filters to [category], or clears the filter when it is null.
  void select(AzkarCategory? category) {
    if (state == category) return;
    state = category;
  }
}

/// The entries for the current filter.
@riverpod
Future<List<Zikr>> azkarFilteredRecords(Ref ref) {
  final category = ref.watch(selectedAzkarCategoryProvider);
  final repository = ref.watch(azkarRepositoryProvider);
  return category == null ? repository.all() : repository.byCategory(category);
}

/// The content-check result for the whole collection.
///
/// Shown by the demo UI and asserted by the tests, so the content boundary is
/// exercised at runtime rather than only in a unit test.
@riverpod
Future<AzkarValidationResult> azkarValidation(Ref ref) async {
  final records = await ref.watch(azkarRepositoryProvider).all();
  return const AzkarContentValidator().validateForImport(records);
}
