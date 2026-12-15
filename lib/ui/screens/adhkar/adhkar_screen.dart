import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_category_card.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_hero_card.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_reminder_strip.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_style.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// الأذكار — the Adhkar landing screen.
///
/// Top to bottom: the heading, the hero (tagline + gold ornament + the verse on
/// the owner's artwork), the «مجموعات الأذكار» label, the two-column grid of
/// six categories, and the closing reminder strip.
///
/// It is **a tab body, not a screen of its own**: no bottom bar, no settings
/// gear, no logo and no top pill — those belong to the shell — and it takes the
/// shell's [scrollController] the way every other tab does, so tapping the tab
/// it is on still scrolls it to the top. Mount it as one more page of
/// `AppShell`'s `_tabViews` (and add its destination to `KhatwaBottomNav`), or
/// push it as a sub-route; both work unchanged.
///
/// **No async source exists**, so the six categories are the design's own
/// static metadata (see [adhkarCategories]): there is no loading skeleton to
/// reveal and none is faked. The one reachable state is an empty list, which
/// shows the app's shared `KhatwaEmptyState`. A caller that later has real
/// categories passes them through [categories] — and the moment a real provider
/// exists, `KhatwaLoadGate` is what should wrap it.
///
/// **Controls that lead nowhere are not drawn.** [onOpenCategory] and
/// [onViewAll] are optional: with the reading screen unbuilt and no "all
/// categories" destination, the cards are styled exactly as the design shows
/// but carry no press feedback and no button role, and «عرض الكل» is hidden.
/// Wiring a destination is what makes them live — nothing else changes.
class AdhkarScreen extends StatelessWidget {
  /// Creates the Adhkar landing screen.
  const AdhkarScreen({
    required this.scrollController,
    this.onOpenCategory,
    this.onViewAll,
    this.categories,
    super.key,
  });

  /// Drives this tab's scroll position; the shell owns it, so tapping the
  /// active tab can scroll the screen back to the top.
  final ScrollController scrollController;

  /// Opens one category's adhkar. See the class docs — `null` leaves every card
  /// inert.
  final ValueChanged<AdhkarCategoryId>? onOpenCategory;

  /// Opens a "all categories" destination. `null` hides the «عرض الكل» chip
  /// rather than drawing a control that does nothing.
  final VoidCallback? onViewAll;

  /// The categories to draw, in RTL grid order. Defaults to the six the design
  /// defines; pass a list to drive the screen from real data later.
  final List<AdhkarCategoryView>? categories;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final items = categories ?? adhkarCategories(l10n);
    // The grid's rows grow with the member's font so a two-line name never
    // spills out of its tile; the clamp stops a huge scale from turning six
    // tiles into six screens.
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3);
    final openCategory = onOpenCategory;
    final viewAll = onViewAll;

    final CustomScrollView scroll = CustomScrollView(
      controller: scrollController,
      physics: const ClampingScrollPhysics(),
      slivers: <Widget>[
        SliverPadding(
          padding: EdgeInsetsDirectional.fromSTEB(
            KhatwaSpace.page,
            16,
            KhatwaSpace.page,
            0,
          ),
          sliver: SliverList.list(
            children: <Widget>[
              // The page's own title, at the design system's sub-screen size —
              // the hero does not repeat it.
              Semantics(
                header: true,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    l10n.adhkar,
                    style: KhatwaText.screenTitle(t.ink),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const AdhkarHeroCard(),
              const SizedBox(height: 22),
              _SectionRow(
                title: l10n.adhkarCategoriesTitle,
                viewAllLabel: viewAll == null ? null : l10n.adhkarViewAll,
                onViewAll: viewAll,
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
        if (items.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: KhatwaEmptyState(
                icon: Lu.bookOpen,
                title: l10n.adhkar,
                detail: l10n.adhkarEmpty,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              KhatwaSpace.page,
              0,
              KhatwaSpace.page,
              0,
            ),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: AdhkarStyle.gridGap,
                mainAxisSpacing: AdhkarStyle.gridGap,
                mainAxisExtent: AdhkarStyle.cardHeight * textScale,
              ),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final category = items[index];
                return AdhkarCategoryCard(
                  category: category,
                  onTap: openCategory == null
                      ? null
                      : () => openCategory(category.id),
                );
              },
            ),
          ),
        SliverPadding(
          // 122 dp is the clearance every tab keeps for the floating bar.
          padding: const EdgeInsetsDirectional.fromSTEB(
            KhatwaSpace.page,
            16,
            KhatwaSpace.page,
            122,
          ),
          sliver: SliverList.list(
            children: <Widget>[AdhkarReminderStrip(text: l10n.adhkarReminder)],
          ),
        ),
      ],
    );

    final wide = MediaQuery.sizeOf(context).width >= 600;
    return SafeArea(
      child: wide ? Center(child: SizedBox(width: 560, child: scroll)) : scroll,
    );
  }
}

/// «مجموعات الأذكار» with its grid mark, and the optional «عرض الكل» chip at
/// the far end.
class _SectionRow extends StatelessWidget {
  const _SectionRow({required this.title, this.viewAllLabel, this.onViewAll});

  final String title;
  final String? viewAllLabel;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final label = viewAllLabel;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        children: <Widget>[
          Icon(AdhkarIcons.categories, size: 22, color: t.goldText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: t.ink,
              ),
            ),
          ),
          if (label != null)
            // A 48 dp tap area around the 34 dp chip, as the design asks.
            SizedBox(
              height: 48,
              child: Center(
                child: _ViewAllChip(
                  label: label,
                  onTap: onViewAll,
                  goldText: t.goldText,
                  border: t.gold2,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The outlined «عرض الكل» chip with the forward arrow.
class _ViewAllChip extends StatelessWidget {
  const _ViewAllChip({
    required this.label,
    required this.onTap,
    required this.goldText,
    required this.border,
  });

  final String label;
  final VoidCallback? onTap;
  final Color goldText;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(color: border.withValues(alpha: 0.55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 34),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  label,
                  maxLines: 1,
                  style: KhatwaText.sectionLabel(goldText),
                ),
                const SizedBox(width: 4),
                Icon(AdhkarIcons.viewAll, size: 14, color: goldText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
