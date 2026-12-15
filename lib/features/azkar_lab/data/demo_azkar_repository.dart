import 'package:khatwa/features/azkar_lab/data/azkar_repository.dart';
import 'package:khatwa/features/azkar_lab/data/demo_azkar_data.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/azkar_validation.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr_ordering.dart';

/// An in-memory [AzkarRepository] over a fixed list of records.
///
/// The list is validated once and sorted once, at construction, so a broken
/// content edit fails in the test suite instead of silently reaching a screen.
/// The data is entirely local: there is no network, no database, no credential
/// and no production service of any kind.
///
/// Ordering follows the one rule in `zikr_ordering.dart`: `all()` is ordered by
/// category, then `order`, then `id`; `byCategory()` keeps the same within a
/// category. Equal `order` values are allowed and resolved by `id`, so an edit
/// never depends on the order records were written in.
class InMemoryAzkarRepository implements AzkarRepository {
  /// Creates a repository over [records], defaulting to the demo records.
  ///
  /// Throws [AzkarContentException] when [records] violates the content rules.
  InMemoryAzkarRepository({
    List<Zikr> records = kDemoAzkarRecords,
    AzkarContentValidator validator = const AzkarContentValidator(),
  }) : _records = List<Zikr>.unmodifiable(_prepare(records, validator));

  final List<Zikr> _records;

  static List<Zikr> _prepare(
    List<Zikr> records,
    AzkarContentValidator validator,
  ) {
    final result = validator.validateAll(records);
    if (result.isInvalid) {
      throw AzkarContentException(
        'the content source is invalid: ${result.problems.join('; ')}',
      );
    }
    final sorted = [...records]..sort(compareZikrForDisplay);
    return sorted;
  }

  @override
  Future<List<Zikr>> all() async => _records;

  @override
  Future<List<Zikr>> byCategory(AzkarCategory category) async =>
      List<Zikr>.unmodifiable(
        _records.where((zikr) => zikr.category == category),
      );
}
