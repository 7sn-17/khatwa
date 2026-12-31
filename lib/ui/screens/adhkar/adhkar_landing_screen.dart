import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/adhkar/application/adhkar_card_schedule.dart';
import 'package:khatwa/features/adhkar/application/adhkar_clock.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/application/adhkar_windows.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/prayer/application/prayer_providers.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_dhikr_sheet.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_content.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_view.dart';
import 'package:khatwa/ui/screens/adhkar/open_adhkar_category.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// الأذكار — the production landing screen, opened from «عُدّة».
///
/// Loads the bundled adhkar content, shows the six categories with their real
/// counts, and opens each category's reading screen. Back returns to «عُدّة»;
/// back from a category returns here as it was left.
class AdhkarLandingScreen extends StatefulWidget {
  /// Creates the landing screen. [content] is injectable for tests; the real
  /// screen loads the bundled assets.
  const AdhkarLandingScreen({
    super.key,
    this.content,
    this.scrollController,
    this.progressService,
  });

  /// Pre-loaded content for tests; null loads the bundled files.
  final AdhkarContent? content;

  /// Optional scroll controller; a pushed screen owns one when omitted.
  final ScrollController? scrollController;

  /// Shared Adhkar progress service; null keeps the screen local-only (tests).
  final AdhkarProgressService? progressService;

  @override
  State<AdhkarLandingScreen> createState() => _AdhkarLandingScreenState();
}

class _AdhkarLandingScreenState extends State<AdhkarLandingScreen> {
  ScrollController? _ownedScroll;
  late Future<AdhkarContent> _content;
  bool _precached = false;

  ScrollController get _scroll =>
      widget.scrollController ?? (_ownedScroll ??= ScrollController());

  @override
  void initState() {
    super.initState();
    _content = _load();
  }

  Future<AdhkarContent> _load() {
    final injected = widget.content;
    return injected != null
        ? Future<AdhkarContent>.syncValue(injected)
        : AdhkarContent.load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final heroWidth = (MediaQuery.sizeOf(context).width * dpr).round();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final entry in kAdhkarImageAssets.entries) {
        final path = entry.value;
        if (path == null) continue;
        unawaited(
          precacheImage(ResizeImage(AssetImage(path), height: 480), context),
        );
        if (entry.key == AdhkarImageSlot.image01 ||
            entry.key == AdhkarImageSlot.image08) {
          unawaited(
            precacheImage(
              ResizeImage(AssetImage(path), width: heroWidth),
              context,
            ),
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _ownedScroll?.dispose();
    super.dispose();
  }

  void _retry() => setState(() => _content = _load());

  bool get _night => Theme.of(context).brightness == Brightness.dark;

  String? _afterPrayerKey() {
    try {
      final controller = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(prayerControllerProvider);
      final today = controller.today;
      return currentAfterPrayerKey(
        controller.now,
        fajr: today[Prayer.fajr],
        dhuhr: today[Prayer.dhuhr],
        asr: today[Prayer.asr],
        maghrib: today[Prayer.maghrib],
        isha: today[Prayer.isha],
      );
    } on Object {
      return currentAfterPrayerKey(DateTime.now());
    }
  }

  AdhkarWindowClock? _windowClock() {
    try {
      final controller = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(prayerControllerProvider);
      return adhkarWindowClockFor(controller);
    } on Object {
      return null;
    }
  }

  Future<void> _open(AdhkarContent content, AdhkarCategoryId id) =>
      openAdhkarCategory(
        context,
        id,
        content: content,
        progress: widget.progressService,
        prayerKey: id == AdhkarCategoryId.afterPrayer
            ? _afterPrayerKey()
            : null,
        windowClock: _windowClock(),
      );

  List<AdhkarCategoryView> _categories(
    AppLocalizations l10n,
    AdhkarContent content,
  ) => <AdhkarCategoryView>[
    for (final c in adhkarCategories(l10n))
      AdhkarCategoryView(
        id: c.id,
        title: c.title,
        subtitle: c.subtitle,
        slot: c.slot,
        badge: c.badge,
        count: content.forCategory(c.id).length,
      ),
  ];

  AdhkarDailyDhikr _daily(AdhkarContent content) {
    final items = content.forCategory(AdhkarCategoryId.morning);
    final item = items.isEmpty ? null : items.first;
    return AdhkarDailyDhikr(
      id: item?.id ?? 'daily',
      text: item?.text ?? '',
      source: item?.reference,
      repeat: item != null && item.repeat > 1 ? '${item.repeat}' : null,
    );
  }

  Widget _body(BuildContext context, AdhkarContent content) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Stack(
      children: <Widget>[
        AdhkarLandingView(
          scrollController: _scroll,
          categories: _categories(l10n, content),
          dhikr: _daily(content),
          onOpenDhikr: () =>
              unawaited(showAdhkarDhikrSheet(context, _daily(content))),
          onOpenCategory: (id) => unawaited(_open(content, id)),
          imageSlot: _night ? AdhkarImageSlot.image08 : AdhkarImageSlot.image01,
        ),
        Positioned(
          top: 0,
          left: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Material(
                color: t.card.withValues(alpha: 0.88),
                shape: CircleBorder(
                  side: BorderSide(color: t.line, width: 0.8),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('adhkar_landing_back'),
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.of(context).maybePop(),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: Icon(Lu.arrowLeft, color: t.ink, size: 22),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      body: FutureBuilder<AdhkarContent>(
        future: _content,
        builder: (context, snapshot) {
          final content = snapshot.data;
          if (content != null) return _body(context, content);
          if (snapshot.hasError) {
            return KhatwaEmptyState(
              icon: Lu.bookOpen,
              title: l10n.adhkar,
              detail: l10n.errorGeneric,
              actionLabel: l10n.startupRetry,
              onAction: _retry,
            );
          }
          return Center(child: CircularProgressIndicator(color: t.pri));
        },
      ),
    );
  }
}
