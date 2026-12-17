import 'package:khatwa/adhkar_preview/adhkar_content.dart';
import 'package:khatwa/core/theme/app_theme.dart' show khatwaThemeNotifier;
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_screen.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Hosts the existing Adhkar landing screen and wires each of its category
/// cards to the existing reading screen — the integration layer, no third
/// design.
///
/// The landing screen is used exactly as designed (it is not rebuilt here); the
/// reading screen is the restored, approved one. The host only supplies the
/// `onOpenCategory` callback and a day/night toggle for the preview.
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

  void _open(AdhkarCategoryId id) {
    final l10n = AppLocalizations.of(context);
    final category = adhkarCategories(l10n).firstWhere((c) => c.id == id);
    final night = Theme.of(context).brightness == Brightness.dark;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdhkarReadingScreen(
          title: category.title,
          subtitle: category.subtitle,
          items: widget.content.forCategory(id),
          variant: night ? AdhkarVariant.night : AdhkarVariant.day,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        children: <Widget>[
          AdhkarScreen(scrollController: _scroll, onOpenCategory: _open),
          PositionedDirectional(
            top: 0,
            start: 0,
            child: SafeArea(
              child: IconButton(
                tooltip: 'تبديل الوضع',
                onPressed: khatwaThemeNotifier.toggle,
                icon: Icon(
                  Theme.of(context).brightness == Brightness.dark
                      ? Lu.sun
                      : Lu.moon,
                  color: t.ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
