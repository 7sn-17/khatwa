import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';
import 'package:khatwa/features/azkar_lab/domain/source_reference.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

/// Helpers for the Azkar Lab tests. This file has no `_test` suffix, so it is
/// imported rather than run as a test file.

/// A structurally valid, recognisably fake citation.
const SourceReference kTestReference = SourceReference(
  kind: SourceKind.book,
  collection: 'كتاب اختبار',
  location: 'صفحة ١',
);

/// Builds a citation, defaulting to something structurally valid.
SourceReference testReference({
  SourceKind kind = SourceKind.book,
  String collection = 'كتاب اختبار',
  String? location = 'صفحة ١',
  String? attribution,
  String? url,
}) => SourceReference(
  kind: kind,
  collection: collection,
  location: location,
  attribution: attribution,
  url: url,
);

/// Review evidence that is complete enough to support `verified`.
ContentReview testReview({String reviewer = 'مراجع الاختبار'}) =>
    ContentReview(reviewer: reviewer, reviewedAt: DateTime.utc(2026, 12, 15));

/// Builds a record that is structurally valid and `draft` by default.
///
/// Pass `reference: null` for a record with no citation, and
/// `status`/`review` to model a lifecycle state.
Zikr testZikr({
  String id = 'ok-1',
  AzkarCategory category = AzkarCategory.general,
  String text = 'نصّ اختبار',
  int repeatCount = 1,
  ContentStatus status = ContentStatus.draft,
  SourceReference? reference = kTestReference,
  ContentReview? review,
  int order = 0,
}) => Zikr(
  id: id,
  category: category,
  text: text,
  repeatCount: repeatCount,
  status: status,
  reference: reference,
  review: review,
  order: order,
);
