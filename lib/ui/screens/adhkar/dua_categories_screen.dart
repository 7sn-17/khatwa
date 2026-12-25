import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_header.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_card.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_style.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The doors of «الأدعية»: thirteen image cards in Khatwa's own grid language.
///
/// Each card shows its real number of supplications and opens that door in the
/// same [AdhkarReadingScreen] every other adhkar category uses. Back returns to
/// this picker; back again returns to the Adhkar landing.
class DuaCategoriesScreen extends StatelessWidget {
  const DuaCategoriesScreen({
    required this.content,
    this.progress,
    this.day,
    super.key,
  });

  final AdhkarContent content;
  final AdhkarProgressService? progress;
  final DateTime? day;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final counts = <DuaCategoryId, int>{
      for (final id in DuaCategoryId.values)
        id: content.duaCategoryCount(id.name),
    };
    final categories = duaCategories(l10n, counts: counts);
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
    final rowGrowth = 1 + (textScale - 1) * 0.65;
    final headerImage =
        kAdhkarImageAssets[AdhkarImageSlot.image06] ??
        kAdhkarImageAssets[AdhkarImageSlot.image01]!;

    return Scaffold(
      backgroundColor: t.bg,
      body: CustomScrollView(
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: AdhkarHeader(
              title: l10n.adhkarDuas,
              subtitle: l10n.adhkarDuasSub,
              imageAsset: headerImage,
              palette: AdhkarPalette.overlay,
              onBack: () => Navigator.maybePop(context),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AdhkarLandingStyle.pageInset + 4,
              14,
              AdhkarLandingStyle.pageInset + 4,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: <Widget>[
                  Icon(AdhkarIcons.categories, size: 21, color: t.goldText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.adhkarDuasCategoriesTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: t.ink,
                          ),
                        ),
                        Text(
                          l10n.adhkarDuasCategoriesSub,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: t.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AdhkarLandingStyle.pageInset,
              10,
              AdhkarLandingStyle.pageInset,
              0,
            ),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: AdhkarLandingStyle.gridGap,
                mainAxisSpacing: AdhkarLandingStyle.gridGap,
                childAspectRatio:
                    (1 / AdhkarLandingStyle.cardRatio) / rowGrowth,
              ),
              itemCount: categories.length,
              itemBuilder: (context, index) {
                final category = categories[index];
                final id = DuaCategoryId.values[index];
                return AdhkarLandingCard(
                  category: category,
                  countLabel: adhkarCountLabel(l10n, category),
                  onTap: () => _open(context, category, id),
                );
              },
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    AdhkarCategoryView category,
    DuaCategoryId id,
  ) async {
    final items = content.forDuaCategory(id.name);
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
          progressCategory: AdhkarCategoryId.duas,
          progressKey: 'duas_${id.name}',
          progressDay: day,
        ),
      ),
    );
  }
}
