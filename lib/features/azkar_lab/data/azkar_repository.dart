import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

/// Raised when a content source is structurally invalid.
///
/// A source that fails its own content rules must fail loudly at load time, not
/// paint a broken list later — that is what keeps a bad content edit a test
/// failure instead of a user-visible defect.
class AzkarContentException implements Exception {
  /// Creates an exception carrying a human-readable [message].
  const AzkarContentException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'AzkarContentException: $message';
}

/// Read access to a collection of [Zikr] entries.
///
/// The lab depends on this interface, never on a concrete source, so the local
/// demo data can later be swapped for verified content — or a future backend —
/// without touching the domain, the validators or the UI. Nothing here is
/// asynchronous *by accident*: a real source will be, and the whole module is
/// shaped to await it from the start.
abstract interface class AzkarRepository {
  /// Every entry, ordered by category, then [Zikr.order], then [Zikr.id].
  ///
  /// The returned list is unmodifiable, so a caller cannot change the source.
  Future<List<Zikr>> all();

  /// The entries in [category], ordered by [Zikr.order] then [Zikr.id].
  ///
  /// The returned list is unmodifiable.
  Future<List<Zikr>> byCategory(AzkarCategory category);
}
