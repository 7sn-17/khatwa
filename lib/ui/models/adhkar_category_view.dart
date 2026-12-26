import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// A category on the Adhkar screen, in the order the grid lays it out.
///
/// The order is RTL: the first entry is the top-**right** card, and the grid
/// fills right to left, row by row.
enum AdhkarCategoryId {
  /// أذكار الصباح.
  morning,

  /// أذكار المساء.
  evening,

  /// أذكار النوم.
  sleep,

  /// أذكار الصلاة.
  afterPrayer,

  /// أذكار متنوعة.
  misc,

  /// الأدعية.
  duas,
}

/// One category as the grid draws it: the words, the badge and the artwork
/// slot, plus an optional count.
///
/// This is a **presentation** model (it lives in `ui/models`, beside
/// `UiGroup`/`UiMember`) and holds no data-layer type. Its words arrive already
/// localised, so a widget never reaches for a string itself.
class AdhkarCategoryView {
  /// Creates a category tile's model.
  const AdhkarCategoryView({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.slot,
    required this.badge,
    this.crop,
    this.count,
  });

  /// Which category this is.
  final AdhkarCategoryId id;

  /// Optional photo crop for a card that shares one of the six category ids
  /// (the Dua category picker reuses the same card artwork slots).
  final Alignment? crop;

  /// The category's name («أذكار الصباح»).
  final String title;

  /// The one-line promise under the name («بداية مباركة»).
  final String subtitle;

  /// The artwork slot the card paints.
  final AdhkarImageSlot slot;

  /// The badge glyph, from [AdhkarIcons].
  final IconData badge;

  /// How many adhkar the category holds, or `null` when no real source supplies
  /// it.
  ///
  /// **`null` hides the footer count entirely** — a number is shown only when
  /// something can vouch for it, so this field is never filled with a guess.
  final int? count;

  /// Whether this is the supplication category (its count is «دعاء», not
  /// «ذكر»).
  bool get isDua => id == AdhkarCategoryId.duas;
}

/// The six categories, in the grid's own order, with their Arabic words.
///
/// The words come from l10n, never from Dart literals. Ids, badges and artwork
/// slots are static presentation metadata (there is no Adhkar data source yet),
/// so the list is built here rather than fetched.
List<AdhkarCategoryView> adhkarCategories(AppLocalizations l10n) =>
    <AdhkarCategoryView>[
      AdhkarCategoryView(
        id: AdhkarCategoryId.morning,
        title: l10n.adhkarMorning,
        subtitle: l10n.adhkarMorningSub,
        slot: AdhkarImageSlot.image02,
        badge: AdhkarIcons.morning,
      ),
      AdhkarCategoryView(
        id: AdhkarCategoryId.evening,
        title: l10n.adhkarEvening,
        subtitle: l10n.adhkarEveningSub,
        slot: AdhkarImageSlot.image03,
        badge: AdhkarIcons.evening,
      ),
      AdhkarCategoryView(
        id: AdhkarCategoryId.sleep,
        title: l10n.adhkarSleep,
        subtitle: l10n.adhkarSleepSub,
        slot: AdhkarImageSlot.image05,
        badge: AdhkarIcons.sleep,
      ),
      AdhkarCategoryView(
        id: AdhkarCategoryId.afterPrayer,
        title: l10n.adhkarAfterPrayer,
        subtitle: l10n.adhkarAfterPrayerSub,
        slot: AdhkarImageSlot.image04,
        badge: AdhkarIcons.afterPrayer,
      ),
      AdhkarCategoryView(
        id: AdhkarCategoryId.misc,
        title: l10n.adhkarMisc,
        subtitle: l10n.adhkarMiscSub,
        slot: AdhkarImageSlot.image07,
        badge: AdhkarIcons.misc,
      ),
      AdhkarCategoryView(
        id: AdhkarCategoryId.duas,
        title: l10n.adhkarDuas,
        subtitle: l10n.adhkarDuasSub,
        slot: AdhkarImageSlot.image06,
        badge: AdhkarIcons.duas,
      ),
    ];

/// The footer's words for [category]'s count, or `null` when it has none.
///
/// Kept here, beside the model, so the plural rules live in one place: an
/// azkar category counts «ذكر/أذكار» and the supplication one counts
/// «دعاء/أدعية».
String? adhkarCountLabel(AppLocalizations l10n, AdhkarCategoryView category) {
  final count = category.count;
  if (count == null) return null;
  return category.isDua ? l10n.adhkarDuaCount(count) : l10n.adhkarCount(count);
}

/// The doors of the supplications collection (الأدعية), in picker order.
///
/// Each existing dua belongs to exactly one door; the enum names match the
/// `category` keys in `assets/adhkar_content/duas.json`.
enum DuaCategoryId {
  /// الهم والقلق والفرج.
  distress,

  /// الرزق والبركة.
  provision,

  /// العافية والشفاء.
  healing,

  /// العلم والدراسة والامتحانات.
  study,

  /// الاستغفار والتوبة.
  forgiveness,

  /// الصلاة والعبادة.
  prayer,

  /// النوم والاستيقاظ.
  sleep,

  /// الطعام واللباس والمنزل.
  daily,

  /// الحماية من الشرور.
  protection,

  /// المطر والرياح والأيام.
  nature,

  /// الآخرة والجنائز.
  afterlife,

  /// الأدعية الجامعة.
  general,

  /// أدعية الصباح والمساء.
  morningEvening;

  /// The key stored in `duas.json`'s `category` field.
  String get key => this == morningEvening ? 'morning_evening' : name;
}

/// The Dua category cards, built from the app's own l10n and artwork slots.
///
/// [counts] maps each door to its real number of supplications; when omitted
/// the count is hidden rather than invented.
List<AdhkarCategoryView> duaCategories(
  AppLocalizations l10n, {
  Map<DuaCategoryId, int>? counts,
}) => <AdhkarCategoryView>[
  for (final id in DuaCategoryId.values)
    AdhkarCategoryView(
      id: AdhkarCategoryId.duas,
      title: switch (id) {
        DuaCategoryId.distress => l10n.duaCatDistress,
        DuaCategoryId.provision => l10n.duaCatProvision,
        DuaCategoryId.healing => l10n.duaCatHealing,
        DuaCategoryId.study => l10n.duaCatStudy,
        DuaCategoryId.forgiveness => l10n.duaCatForgiveness,
        DuaCategoryId.prayer => l10n.duaCatPrayer,
        DuaCategoryId.sleep => l10n.duaCatSleep,
        DuaCategoryId.daily => l10n.duaCatDaily,
        DuaCategoryId.protection => l10n.duaCatProtection,
        DuaCategoryId.nature => l10n.duaCatNature,
        DuaCategoryId.afterlife => l10n.duaCatAfterlife,
        DuaCategoryId.general => l10n.duaCatGeneral,
        DuaCategoryId.morningEvening => l10n.duaCatMorningEvening,
      },
      subtitle: switch (id) {
        DuaCategoryId.distress => l10n.duaCatDistressSub,
        DuaCategoryId.provision => l10n.duaCatProvisionSub,
        DuaCategoryId.healing => l10n.duaCatHealingSub,
        DuaCategoryId.study => l10n.duaCatStudySub,
        DuaCategoryId.forgiveness => l10n.duaCatForgivenessSub,
        DuaCategoryId.prayer => l10n.duaCatPrayerSub,
        DuaCategoryId.sleep => l10n.duaCatSleepSub,
        DuaCategoryId.daily => l10n.duaCatDailySub,
        DuaCategoryId.protection => l10n.duaCatProtectionSub,
        DuaCategoryId.nature => l10n.duaCatNatureSub,
        DuaCategoryId.afterlife => l10n.duaCatAfterlifeSub,
        DuaCategoryId.general => l10n.duaCatGeneralSub,
        DuaCategoryId.morningEvening => l10n.duaCatMorningEveningSub,
      },
      slot: switch (id) {
        DuaCategoryId.distress => AdhkarImageSlot.image06,
        DuaCategoryId.provision => AdhkarImageSlot.image02,
        DuaCategoryId.healing => AdhkarImageSlot.image07,
        DuaCategoryId.study => AdhkarImageSlot.image07,
        DuaCategoryId.forgiveness => AdhkarImageSlot.image03,
        DuaCategoryId.prayer => AdhkarImageSlot.image04,
        DuaCategoryId.sleep => AdhkarImageSlot.image05,
        DuaCategoryId.daily => AdhkarImageSlot.image07,
        DuaCategoryId.protection => AdhkarImageSlot.image03,
        DuaCategoryId.nature => AdhkarImageSlot.image02,
        DuaCategoryId.afterlife => AdhkarImageSlot.image08,
        DuaCategoryId.general => AdhkarImageSlot.image06,
        DuaCategoryId.morningEvening => AdhkarImageSlot.image02,
      },
      badge: switch (id) {
        DuaCategoryId.distress => LucideIcons.heart,
        DuaCategoryId.provision => LucideIcons.sprout,
        DuaCategoryId.healing => LucideIcons.sparkles,
        DuaCategoryId.study => LucideIcons.bookOpen,
        DuaCategoryId.forgiveness => LucideIcons.rotateCw,
        DuaCategoryId.prayer => LucideIcons.bookOpenCheck,
        DuaCategoryId.sleep => LucideIcons.moonStar,
        DuaCategoryId.daily => LucideIcons.house,
        DuaCategoryId.protection => LucideIcons.shield,
        DuaCategoryId.nature => LucideIcons.cloudSun,
        DuaCategoryId.afterlife => LucideIcons.feather,
        DuaCategoryId.general => LucideIcons.messageCircle,
        DuaCategoryId.morningEvening => LucideIcons.sunset,
      },
      crop: Alignment.centerLeft,
      count: counts?[id],
    ),
];
