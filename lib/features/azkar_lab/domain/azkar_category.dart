/// The buckets an Azkar entry belongs to.
///
/// This file defines **structure, not content**: it says where future entries
/// will live and deliberately ships none. The Arabic titles are the ordinary
/// names of each bucket and, like every other field, are subject to the content
/// review that must precede integration (see `docs/azkar-lab.md`).
library;

/// One category of remembrance.
///
/// [id] is the stable key (persisted, and safe to rename the label around);
/// [titleAr] is a display label for the demo UI only. The product's real labels
/// will come from the app's own localization once the feature is designed and
/// approved.
enum AzkarCategory {
  /// Morning remembrances.
  morning('morning', 'أذكار الصباح'),

  /// Evening remembrances.
  evening('evening', 'أذكار المساء'),

  /// Remembrances after the obligatory prayers.
  afterPrayer('after_prayer', 'أذكار بعد الصلاة'),

  /// Remembrances before sleep.
  sleep('sleep', 'أذكار النوم'),

  /// General daily remembrances.
  general('general', 'أذكار عامة'),

  /// Supplications.
  supplication('supplication', 'أدعية');

  const AzkarCategory(this.id, this.titleAr);

  /// Stable identifier; safe to persist and to key content by.
  final String id;

  /// The Arabic display name, for the demo UI only.
  final String titleAr;

  /// The category whose [id] is [id], or null when nothing matches.
  static AzkarCategory? fromId(String id) {
    for (final category in values) {
      if (category.id == id) return category;
    }
    return null;
  }
}
