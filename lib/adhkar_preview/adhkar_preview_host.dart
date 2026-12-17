import 'package:khatwa/adhkar_preview/adhkar_content.dart';
import 'package:khatwa/adhkar_preview/lab/dhikr_detail_sheet.dart';
import 'package:khatwa/adhkar_preview/lab/lab_content.dart';
import 'package:khatwa/adhkar_preview/lab/lab_screen.dart';
import 'package:khatwa/core/theme/app_theme.dart' show khatwaThemeNotifier;
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Hosts the **latest approved** Adhkar landing screen (the refined lab
/// composition) and wires its six category cards to the existing reading
/// screen — no third design, and none of the original first layout.
class AdhkarPreviewHost extends StatefulWidget {
  /// Creates the host over already-loaded [content].
  const AdhkarPreviewHost({required this.content, super.key});

  /// The parsed Adhkar content.
  final AdhkarContent content;

  @override
  State<AdhkarPreviewHost> createState() => _AdhkarPreviewHostState();
}

class _AdhkarPreviewHostState extends State<AdhkarPreviewHost> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool get _night => Theme.of(context).brightness == Brightness.dark;

  void _open(AdhkarCategoryId id) {
    final l10n = AppLocalizations.of(context);
    final category = adhkarCategories(l10n).firstWhere((c) => c.id == id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdhkarReadingScreen(
          title: category.title,
          subtitle: category.subtitle,
          items: widget.content.forCategory(id),
          variant: _night ? AdhkarVariant.night : AdhkarVariant.day,
        ),
      ),
    );
  }

  /// Every category with its real item count, so the cards show a number that
  /// is true rather than the lab's placeholder counts.
  List<AdhkarCategoryView> _categories(AppLocalizations l10n) =>
      <AdhkarCategoryView>[
        for (final c in adhkarCategories(l10n))
          AdhkarCategoryView(
            id: c.id,
            title: c.title,
            subtitle: c.subtitle,
            slot: c.slot,
            badge: c.badge,
            count: widget.content.forCategory(c.id).length,
          ),
      ];

  LabDhikr _daily() {
    final items = widget.content.forCategory(AdhkarCategoryId.morning);
    final item = items.isEmpty ? null : items.first;
    return LabDhikr(
      id: item?.id ?? 'daily',
      text: item?.text ?? '',
      source: item?.reference,
      repeat: item != null && item.repeat > 1 ? '${item.repeat}' : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        children: <Widget>[
          LabScreen(
            scrollController: _scroll,
            categories: _categories(l10n),
            dhikr: _daily(),
            onOpenDhikr: () => showLabDhikrSheet(context, _daily()),
            onOpenCategory: _open,
            imageSlot: _night
                ? AdhkarImageSlot.image08
                : AdhkarImageSlot.image01,
          ),
          PositionedDirectional(
            top: 0,
            start: 0,
            child: SafeArea(
              child: IconButton(
                tooltip: 'تبديل الوضع',
                onPressed: khatwaThemeNotifier.toggle,
                icon: Icon(_night ? Lu.sun : Lu.moon, color: t.ink),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
