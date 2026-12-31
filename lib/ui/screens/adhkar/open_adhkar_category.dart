import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/application/adhkar_windows.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/screens/adhkar/dua_categories_screen.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the existing reading screen for one Adhkar category.
///
/// The landing and the Today card both use this one route so they can never
/// drift apart; [progress] wires the saved per-day progress when available.
Future<void> openAdhkarCategory(
  BuildContext context,
  AdhkarCategoryId id, {
  required AdhkarContent content,
  AdhkarProgressService? progress,
  DateTime? day,
  String? prayerKey,
  AdhkarWindowClock? windowClock,
}) async {
  final l10n = AppLocalizations.of(context);
  final category = adhkarCategories(l10n).firstWhere((c) => c.id == id);
  if (id == AdhkarCategoryId.duas) {
    await Navigator.of(context).push(
      KhatwaSubRoute<void>(
        builder: (_) =>
            DuaCategoriesScreen(content: content, progress: progress, day: day),
      ),
    );
    return;
  }
  final items = content.forCategory(id);
  final headerImage =
      kAdhkarImageAssets[category.slot] ??
      kAdhkarImageAssets[AdhkarImageSlot.image01]!;
  final night = Theme.of(context).brightness == Brightness.dark;
  await Navigator.of(context).push(
    KhatwaSubRoute<void>(
      builder: (_) => AdhkarReadingScreen(
        title: category.title,
        subtitle: category.subtitle,
        items: items,
        variant: night ? AdhkarVariant.night : AdhkarVariant.day,
        headerImageAsset: headerImage,
        progressService: progress,
        progressCategory: id,
        progressKey: id == AdhkarCategoryId.afterPrayer && prayerKey != null
            ? 'after_prayer:$prayerKey'
            : null,
        progressDay: day,
        windowClock: windowClock,
      ),
    ),
  );
}
