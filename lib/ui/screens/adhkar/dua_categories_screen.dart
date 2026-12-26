import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_header.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_style.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The doors of «الأدعية»: thirteen pure-Dart library cards in Khatwa's own
/// colours, each with a real supplication count and no photograph.
///
/// Every card is drawn from the active theme tokens — the emerald hero
/// gradient in the header, and four alternating accent pairs for the cards —
/// so it is at home in light and dark without a single image asset. A door
/// opens its own supplications in the same [AdhkarReadingScreen] every other
/// adhkar category uses, with a matching pure-Dart header.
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
        id: content.duaCategoryCount(id.key),
    };
    final categories = duaCategories(l10n, counts: counts);
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
    final rowGrowth = 1 + (textScale - 1) * 0.65;
    final headerPalette = AdhkarPalette.overlay;

    return Scaffold(
      backgroundColor: t.bg,
      body: CustomScrollView(
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: AdhkarHeader(
              title: l10n.adhkarDuas,
              subtitle: l10n.adhkarDuasSub,
              imageAsset: null,
              palette: headerPalette,
              onBack: () => Navigator.maybePop(context),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AdhkarLandingStyle.pageInset + 8,
              16,
              AdhkarLandingStyle.pageInset + 8,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: t.soft,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(
                      AdhkarIcons.categories,
                      size: 20,
                      color: t.goldText,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          l10n.adhkarDuasCategoriesTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: t.ink,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.adhkarDuasCategoriesSub,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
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
              AdhkarLandingStyle.pageInset + 4,
              12,
              AdhkarLandingStyle.pageInset + 4,
              0,
            ),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 0.96 / rowGrowth,
              ),
              itemCount: categories.length,
              itemBuilder: (context, index) {
                final category = categories[index];
                final id = DuaCategoryId.values[index];
                return _DuaDoorCard(
                  category: category,
                  accentIndex: index,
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
    final items = content.forDuaCategory(id.key);
    final night = Theme.of(context).brightness == Brightness.dark;
    await Navigator.of(context).push(
      KhatwaSubRoute<void>(
        builder: (_) => AdhkarReadingScreen(
          title: category.title,
          subtitle: category.subtitle,
          items: items,
          variant: night ? AdhkarVariant.night : AdhkarVariant.day,
          headerImageAsset: null,
          progressService: progress,
          progressCategory: AdhkarCategoryId.duas,
          progressKey: 'duas_${id.key}',
          progressDay: day,
        ),
      ),
    );
  }
}

/// One pure-Dart door card: a tinted Khatwa gradient, a library icon in a
/// soft medallion, the door's name/subtitle and its real count.
class _DuaDoorCard extends StatelessWidget {
  const _DuaDoorCard({
    required this.category,
    required this.accentIndex,
    required this.countLabel,
    required this.onTap,
  });

  final AdhkarCategoryView category;
  final int accentIndex;
  final String? countLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final (Color accent, Color tint) = _accent(t, accentIndex);
    final base = t.card;
    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: accent.withValues(alpha: 0.20)),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: <Color>[
            base,
            Color.alphaBlend(accent.withValues(alpha: 0.13), base),
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          PositionedDirectional(
            top: -34,
            end: -34,
            child: Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: 0.07),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tint,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.24),
                        ),
                      ),
                      child: Icon(category.badge, size: 20, color: accent),
                    ),
                    const Spacer(),
                    Icon(
                      Lu.chevronLeft,
                      size: 17,
                      color: accent.withValues(alpha: 0.72),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        category.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.start,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          height: 1.28,
                          color: t.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Flexible(
                        child: Text(
                          category.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.start,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: t.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (countLabel != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: accent.withValues(alpha: 0.18)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(AdhkarIcons.count, size: 13, color: accent),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            countLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: accent,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    final semantics = <String>[
      category.title,
      category.subtitle,
      ?countLabel,
    ].join('، ');
    return Semantics(
      button: true,
      label: semantics,
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(22),
            child: card,
          ),
        ),
      ),
    );
  }

  (Color, Color) _accent(KhatwaTokens t, int index) => switch (index % 4) {
    0 => (t.pri, t.soft),
    1 => (t.goldText, t.goldSoft),
    2 => (t.sicBlueFg, t.sicBlueBg),
    _ => (t.sicRoseFg, t.sicRoseBg),
  };
}
