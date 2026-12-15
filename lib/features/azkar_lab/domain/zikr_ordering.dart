/// The **one** ordering rule for Azkar records.
///
/// Presentation never sorts on its own: the repository sorts once with these
/// comparators, so every screen, test and future importer agrees on the order.
///
/// Within a category, records are ordered by `order`, then by `id`. Equal
/// `order` values are therefore **allowed** (a content edit never has to
/// renumber a whole category); the tie is broken deterministically by the
/// stable id, so the result never depends on insertion order.
library;

import 'package:khatwa/features/azkar_lab/domain/zikr.dart';

/// Orders records across the whole collection: category, then within it.
///
/// The category order is the enum's declaration order, which is stable.
int compareZikrForDisplay(Zikr a, Zikr b) {
  final byCategory = a.category.index.compareTo(b.category.index);
  if (byCategory != 0) return byCategory;
  return compareZikrWithinCategory(a, b);
}

/// Orders records inside one category: `order` ascending, then `id` ascending.
int compareZikrWithinCategory(Zikr a, Zikr b) {
  final byOrder = a.order.compareTo(b.order);
  if (byOrder != 0) return byOrder;
  return a.id.compareTo(b.id);
}
