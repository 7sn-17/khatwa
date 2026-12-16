import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/adhkar_preview/lab/dhikr_detail_sheet.dart';
import 'package:khatwa/features/adhkar_preview/lab/lab_content.dart';
import 'package:khatwa/features/adhkar_preview/lab/lab_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_hero_card.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_period.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_style.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// What the preview is showing.
enum AdhkarPreviewView {
  /// The whole screen, exactly as it would ship (header controls aside).
  screen,

  /// The hero alone, with its **day** artwork shown whatever the clock says.
  dayHero,

  /// The hero alone, with its **night** artwork shown whatever the clock says.
  nightHero,

  /// The app's colour tokens for the current theme — the ground, surfaces,
  /// chips, hairlines, type, the action green and gold — plus a primary button,
  /// which the Adhkar screen itself does not draw.
  palette,
}

/// The preview harness: a small, preview-only header over the **real** Adhkar
/// screen.
///
/// Four things it lets the owner judge that a screenshot cannot: the whole
/// screen in both themes (the header's theme control, wired to the app's own
/// `khatwaThemeNotifier`, and therefore to the real `ThemeTransition`), both
/// hero artworks (the `daySlot` / `nightSlot` the hero already takes — the
/// real widget, unmodified), how a card behaves when it has a destination (the
/// simulation switch), and the palette itself — the ground, surfaces, chips,
/// hairlines, type, the action green and gold, plus a real primary button —
/// so the two identities can be compared on the device.
///
/// The header's wording is written inline on purpose: these strings belong to a
/// tool that is deleted, not to the app, so no l10n key is added and no
/// production file is touched. See `docs/adhkar-preview.md`.
class AdhkarPreviewHome extends StatefulWidget {
  /// Creates the preview harness.
  const AdhkarPreviewHome({super.key});

  @override
  State<AdhkarPreviewHome> createState() => _AdhkarPreviewHomeState();
}

class _AdhkarPreviewHomeState extends State<AdhkarPreviewHome> {
  /// The theme choices, in the header's order.
  static const List<ThemeMode> _modes = <ThemeMode>[
    ThemeMode.light,
    ThemeMode.dark,
    ThemeMode.system,
  ];

  static const List<String> _modeLabels = <String>['فاتح', 'غامق', 'النظام'];

  static const List<String> _viewLabels = <String>[
    'الشاشة',
    'نهار',
    'ليل',
    'الألوان',
  ];

  final ScrollController _screenScroll = ScrollController();

  AdhkarPreviewView _view = AdhkarPreviewView.screen;

  /// Whether the cards are given a *simulated* destination, so the press
  /// feedback, the ripple and the «عرض الكل» chip can be felt. Off by default:
  /// the shipped screen has no destination, and the preview opens showing
  /// exactly that.
  bool _simulateDestination = false;

  @override
  void dispose() {
    _screenScroll.dispose();
    super.dispose();
  }

  void _note(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _previewOpen(AdhkarCategoryId id) =>
      _note('محاكاة فتح القسم: ${id.name}');

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _header(t),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _header(KhatwaTokens t) {
    final modeIndex = _modes
        .indexOf(khatwaThemeNotifier.value)
        .clamp(0, _modes.length - 1);
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(
        KhatwaSpace.page,
        10,
        KhatwaSpace.page,
        10,
      ),
      decoration: BoxDecoration(
        color: t.card,
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Lu.eye, size: 18, color: t.goldText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'معاينة شاشة الأذكار',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'أداة مؤقتة — ليست جزءاً من التطبيق وتُحذف قبل الدمج.',
            style: KhatwaText.meta(t.muted),
          ),
          const SizedBox(height: 10),
          SegTabs(
            labels: _viewLabels,
            index: _view.index,
            onChanged: (index) =>
                setState(() => _view = AdhkarPreviewView.values[index]),
            minHeight: 38,
          ),
          const SizedBox(height: 8),
          SegTabs(
            labels: _modeLabels,
            index: modeIndex,
            onChanged: (index) =>
                setState(() => khatwaThemeNotifier.value = _modes[index]),
            minHeight: 38,
          ),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'محاكاة وجود وجهة للأقسام (لتجربة الضغط والانتقال)',
                  style: TextStyle(fontSize: 12, color: t.muted),
                ),
              ),
              Switch(
                value: _simulateDestination,
                onChanged: (value) =>
                    setState(() => _simulateDestination = value),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final dhikr = dailyDhikr(labDhikr(l10n), now);
    return switch (_view) {
      // The refined design: built in the lab, so the production screen and the
      // app itself stay untouched (owner, 2026-12-17).
      AdhkarPreviewView.screen => LabScreen(
        scrollController: _screenScroll,
        categories: labCategories(l10n),
        dhikr: dhikr,
        onOpenDhikr: () => showLabDhikrSheet(context, dhikr),
        imageSlot: isNightNow(now)
            ? AdhkarImageSlot.image08
            : AdhkarImageSlot.image01,
        onOpenCategory: _simulateDestination ? _previewOpen : null,
        onViewAll: _simulateDestination
            ? () => _note('محاكاة فتح «كل الأقسام»')
            : null,
      ),
      AdhkarPreviewView.dayHero => _heroSample(
        slot: AdhkarImageSlot.image01,
        title: 'الهيرو بصورة النهار',
        caption:
            'تُعرض بين 05:00 و18:00 بتوقيت دمشق — والشعار والزخرفة '
            'والآية لا يتغيّران.',
      ),
      AdhkarPreviewView.nightHero => _heroSample(
        slot: AdhkarImageSlot.image08,
        title: 'الهيرو بصورة الليل',
        caption: 'تُعرض بين 18:00 و05:00 بتوقيت دمشق.',
      ),
      AdhkarPreviewView.palette => _paletteSample(),
    };
  }

  /// The two identities, as the tokens that build them.
  ///
  /// The Adhkar screen never draws a primary action or a chip, so its own view
  /// cannot show `pri`, `card2` or a filled button — the four things that say
  /// which identity is active. This view shows them, plus the card strip, so
  /// the owner can check the palette in both modes on the device instead of
  /// trusting a hex list.
  Widget _paletteSample() {
    final t = KhatwaTokens.of(context);
    final rows = <(String, Color)>[
      ('الأرضية', t.bg),
      ('البطاقة', t.card),
      ('الشريحة', t.card2),
      ('الحدود', t.line),
      ('النص', t.ink),
      ('النص الثانوي', t.muted),
      ('الأساسي', t.pri),
      ('الذهبي', t.gold),
      ('نص ذهبي', t.goldText),
      ('شريط البطاقة', AdhkarStyle.footerFill(context)),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsetsDirectional.fromSTEB(
        KhatwaSpace.page,
        16,
        KhatwaSpace.page,
        24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'ألوان الوضع الحالي',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'كل سطح ونص في هذا الوضع. بدّل الوضع من الأعلى وقارن: '
            'الوضعان لا يتشاركان اللون الأساسي، والذهبي لا يتغيّر.',
            style: KhatwaText.meta(t.muted),
          ),
          const SizedBox(height: 16),
          for (final (label, color) in rows) ...<Widget>[
            _Swatch(label: label, color: color, ink: t.ink),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 10),
          // A real primary action — white type on `pri` is the one contrast
          // pair the Adhkar screen cannot show.
          KhatwaButton(
            label: 'زر أساسي',
            onPressed: () => _note('عيّنة ألوان: زر أساسي'),
          ),
        ],
      ),
    );
  }

  /// The real hero with one artwork named for **both** periods, so the chosen
  /// picture is the one on screen whatever the clock says. Nothing in the
  /// screen is changed to make this work: `daySlot` / `nightSlot` already
  /// exist.
  ///
  /// The key is load-bearing. The hero decides its slot **once** (it re-reads
  /// the clock on a resume or at the next 05:00 / 18:00 boundary, never when
  /// its `daySlot` / `nightSlot` change), so without a key the second sample
  /// would inherit the first one's element and keep showing the first
  /// artwork. Keying by slot gives each sample its own hero.
  Widget _heroSample({
    required AdhkarImageSlot slot,
    required String title,
    required String caption,
  }) {
    final t = KhatwaTokens.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsetsDirectional.fromSTEB(
        KhatwaSpace.page,
        16,
        KhatwaSpace.page,
        24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: t.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(caption, style: KhatwaText.meta(t.muted)),
          const SizedBox(height: 14),
          AdhkarHeroCard(
            key: ValueKey<AdhkarImageSlot>(slot),
            daySlot: slot,
            nightSlot: slot,
          ),
        ],
      ),
    );
  }
}

/// One labelled colour swatch in the palette view.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.label, required this.color, required this.ink});

  /// The token's name, in Arabic.
  final String label;

  /// The token's own colour.
  final Color color;

  /// The theme's ink, for the label and a hairline that keeps a white swatch
  /// visible on a white ground.
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 52,
          height: 30,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: ink.withValues(alpha: 0.14)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label, style: TextStyle(fontSize: 13, color: ink)),
        ),
      ],
    );
  }
}
