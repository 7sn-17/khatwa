/// The Azkar Lab's landing composition: the wide hero, the two-column grid of
/// wide rectangular cards, and the closing reminder — the refined design, built
/// **in the lab** so the production screen is untouched (owner, 2026-12-17).
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_card.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_content.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_hero.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_style.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_reminder_strip.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The lab screen.
class AdhkarLandingView extends StatelessWidget {
  /// Creates the lab screen.
  const AdhkarLandingView({
    required this.scrollController,
    required this.categories,
    required this.dhikr,
    required this.onOpenDhikr,
    this.onOpenCategory,
    this.onViewAll,
    this.imageSlot = AdhkarImageSlot.image01,
    super.key,
  });

  /// Drives the tab's scroll position.
  final ScrollController scrollController;

  /// The categories to draw, counts included.
  final List<AdhkarCategoryView> categories;

  /// Today's remembrance, for the hero circle.
  final AdhkarDailyDhikr dhikr;

  /// Opens the remembrance's detail sheet.
  final VoidCallback onOpenDhikr;

  /// Opens one category; `null` leaves every card inert.
  final ValueChanged<AdhkarCategoryId>? onOpenCategory;

  /// Opens "all categories"; `null` hides the chip.
  final VoidCallback? onViewAll;

  /// The hero artwork (the harness drives this from its day/night view).
  final AdhkarImageSlot imageSlot;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final open = onOpenCategory;
    final viewAll = onViewAll;
    // A large system font grows the rows instead of truncating a category
    // name into an ellipsis.
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
    final rowGrowth = 1 + (textScale - 1) * 0.65;

    // The ground is Khatwa's own screen colour — the same token the app paints
    // behind every screen in that mode (the dark token's `bg` in dark),
    // never a new shade (owner, 2026-12-17).
    return ColoredBox(
      color: t.bg,
      child: CustomScrollView(
        controller: scrollController,
        physics: const ClampingScrollPhysics(),
        slivers: <Widget>[
          // Full bleed: the banner touches both edges, as asked.
          SliverToBoxAdapter(
            child: AdhkarLandingHero(
              dhikr: dhikr,
              onOpenDhikr: onOpenDhikr,
              imageSlot: imageSlot,
            ),
          ),
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AdhkarLandingStyle.pageInset + 4,
              14,
              AdhkarLandingStyle.pageInset + 4,
              0,
            ),
            sliver: SliverList.list(
              children: <Widget>[
                _SectionRow(
                  title: l10n.adhkarCategoriesTitle,
                  viewAllLabel: viewAll == null ? null : l10n.adhkarViewAll,
                  onViewAll: viewAll,
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AdhkarLandingStyle.pageInset,
              0,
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
                return AdhkarLandingCard(
                  category: category,
                  countLabel: adhkarCountLabel(l10n, category),
                  onTap: open == null ? null : () => open(category.id),
                );
              },
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                AdhkarLandingStyle.pageInset,
                14,
                AdhkarLandingStyle.pageInset,
                18 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: AdhkarReminderStrip(text: l10n.adhkarReminder),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «مجموعات الأذكار» with its grid mark, and the optional «عرض الكل» chip.
class _SectionRow extends StatelessWidget {
  const _SectionRow({required this.title, this.viewAllLabel, this.onViewAll});

  final String title;
  final String? viewAllLabel;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final label = viewAllLabel;
    return Row(
      children: <Widget>[
        Icon(AdhkarIcons.categories, size: 21, color: t.goldText),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
        ),
        if (label != null)
          Material(
            color: Colors.transparent,
            shape: StadiumBorder(
              side: BorderSide(color: t.gold2.withValues(alpha: 0.55)),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onViewAll,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      label,
                      maxLines: 1,
                      style: KhatwaText.sectionLabel(t.goldText),
                    ),
                    const SizedBox(width: 4),
                    Icon(AdhkarIcons.viewAll, size: 14, color: t.goldText),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
