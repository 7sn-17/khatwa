import 'dart:async';

import 'package:flutter/services.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/application/adhkar_windows.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/adhkar/data/adhkar_progress_store.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_assets.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_card.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_font_picker.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_fonts.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_header.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_share_image.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/features/azkar_lab/reading/dua_screen_header.dart';
import 'package:khatwa/features/azkar_lab/reading/font_size_controls.dart';
import 'package:khatwa/features/azkar_lab/reading/overall_progress.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/widgets/design/khatwa_celebration.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

typedef AdhkarShareHandler = Future<void> Function(AdhkarItem item);

/// One category's reading page with a floating bottom bar.
///
/// The floating pill shows the **remaining** count (required → 0). A tap on the
/// card or pill decrements it; internally the stored counter still counts
/// completed taps (0 → required), so progress and server facts keep their
/// meaning. At zero the card is complete; one more tap resets the cycle and
/// overall progress follows the real completed-item count.
class AdhkarReadingScreen extends StatefulWidget {
  const AdhkarReadingScreen({
    super.key,
    required this.title,
    required this.items,
    this.subtitle,
    this.variant = AdhkarVariant.day,
    this.headerImageAsset = 'assets/adhkar/adhkar_image_01.jpg',
    this.plainHeader = false,
    this.onShareImage,
    this.progressService,
    this.progressCategory,
    this.progressKey,
    this.progressDay,
    this.windowClock,
  });

  final String title;
  final String? subtitle;
  final List<AdhkarItem> items;
  final AdhkarVariant variant;

  /// The header artwork; null draws the pure-Dart Khatwa gradient header.
  final String? headerImageAsset;

  /// Supplication screens have no image/header area at all: a clean centred
  /// title/subtitle header on the page ground replaces [AdhkarHeader].
  final bool plainHeader;

  /// Production uses the card-image renderer; tests can inject a handler.
  final AdhkarShareHandler? onShareImage;

  /// Optional persistent progress service (production passes the shared one).
  final AdhkarProgressService? progressService;

  /// Which category this screen records progress for.
  final AdhkarCategoryId? progressCategory;

  /// Optional local-storage key override (the Dua category picker keeps each
  /// door's counts separate while server facts still use [progressCategory]).
  final String? progressKey;

  /// The local day progress is saved under; null uses today at open.
  final DateTime? progressDay;

  /// Prayer-time window clock from the member's prayer settings. When set,
  /// progress is keyed by the active window anchor (sleep/Isha cross midnight)
  /// and readings outside the agreed window are not counted.
  final AdhkarWindowClock? windowClock;

  @override
  State<AdhkarReadingScreen> createState() => _AdhkarReadingScreenState();
}

class _AdhkarReadingScreenState extends State<AdhkarReadingScreen> {
  late List<int> _counts;
  late List<DateTime?> _startedAt;
  late String _loadedDayKey;
  String? _loadedWindowKey;

  DateTime get _progressDay => widget.progressDay ?? DateTime.now();

  bool get _usesWindows =>
      widget.windowClock != null &&
      widget.progressCategory != null &&
      widget.progressCategory != AdhkarCategoryId.duas;
  double _fontSize = AdhkarStyles.defaultFontSize;
  String _fontFamily = AdhkarStyles.arabicFontFamily;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    _counts = List<int>.filled(widget.items.length, 0);
    _startedAt = List<DateTime?>.filled(widget.items.length, null);
    _loadedDayKey = AdhkarProgressStore.dayKey(_progressDay);
    final service = widget.progressService;
    final savedFont = service?.fontFamily();
    if (savedFont != null) {
      _fontFamily = adhkarFontOptionFor(savedFont).family;
    }
    if (_usesWindows) {
      _applyWindowCounts(_currentWindow());
    } else {
      final key = _localCategoryKey;
      if (service != null && key != null) {
        final saved = service.progressFor(_progressDay, key);
        _loadedDayKey = AdhkarProgressStore.dayKey(_progressDay);
        _applyCounts(saved.counts);
      }
    }
  }

  AdhkarWindow? _currentWindow() {
    final clock = widget.windowClock;
    final category = widget.progressCategory;
    if (clock == null ||
        category == null ||
        category == AdhkarCategoryId.duas) {
      return null;
    }
    return clock.activeForCategory(kCategoryKey[category] ?? category.name);
  }

  void _applyCounts(Map<String, int> counts) {
    for (var i = 0; i < widget.items.length; i++) {
      final item = widget.items[i];
      final value = counts[item.id] ?? 0;
      _counts[i] = value <= 0
          ? 0
          : value >= item.repeat
          ? item.repeat
          : value;
      _startedAt[i] = null;
    }
  }

  void _applyWindowCounts(AdhkarWindow? window) {
    if (window == null) {
      _counts = List<int>.filled(widget.items.length, 0);
      _startedAt = List<DateTime?>.filled(widget.items.length, null);
      _loadedWindowKey = null;
      _loadedDayKey = '';
      return;
    }
    _loadedWindowKey = window.windowKey;
    _loadedDayKey = AdhkarProgressStore.anchorKey(window.anchorDay);
    final service = widget.progressService;
    if (service == null) {
      _applyCounts(const <String, int>{});
    } else {
      _applyCounts(service.progressForWindow(window).counts);
    }
  }

  /// The key used for local progress: the Dua doors override it so each door
  /// keeps its own counts without colliding with the other doors.
  String? get _localCategoryKey {
    final category = widget.progressCategory;
    if (category == null) return null;
    return widget.progressKey ?? kCategoryKey[category] ?? category.name;
  }

  /// The category sent to the server; Dua doors all use the server's `duas`.
  String? get _eventCategory {
    final category = widget.progressCategory;
    if (category == null) return null;
    return kCategoryKey[category] ?? category.name;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final width = (MediaQuery.sizeOf(context).width * dpr).round();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final headerImage = widget.headerImageAsset;
      if (!widget.plainHeader && headerImage != null) {
        unawaited(
          precacheImage(
            ResizeImage(AssetImage(headerImage), width: width),
            context,
          ),
        );
      }
      for (final path in <String>[
        AdhkarAssets.landscape(widget.variant),
        AdhkarAssets.cornerOrnament(widget.variant),
      ]) {
        unawaited(
          precacheImage(ResizeImage(AssetImage(path), width: width), context),
        );
      }
    });
  }

  int get _completed {
    var done = 0;
    for (var i = 0; i < widget.items.length; i++) {
      if (_counts[i] >= widget.items[i].repeat) done++;
    }
    return done;
  }

  void _repeat(int i) {
    final useWindows = _usesWindows;
    AdhkarWindow? window;
    if (useWindows) {
      // Crossing a window boundary (Fajr, a prayer, 09:00, 18:00) starts the
      // new window's progress and never carries counts across windows.
      window = _currentWindow();
      if (window?.windowKey != _loadedWindowKey) {
        setState(() {
          _applyWindowCounts(window);
        });
      }
    } else {
      // Legacy/test path: crossing Damascus midnight starts a fresh day.
      final todayKey = AdhkarProgressStore.dayKey(_progressDay);
      if (todayKey != _loadedDayKey) {
        setState(() {
          for (var j = 0; j < _counts.length; j++) {
            _counts[j] = 0;
            _startedAt[j] = null;
          }
          _loadedDayKey = todayKey;
        });
      }
    }
    final required = widget.items[i].repeat;
    // A completed dhikr is final for today: further taps do nothing at all —
    // no haptic, no reset and no new count.
    if (_counts[i] >= required) return;
    unawaited(HapticFeedback.selectionClick());
    final now = DateTime.now();
    final wasGroupComplete =
        widget.items.isNotEmpty && _completed == widget.items.length;
    var completedNow = false;
    var started = now;
    setState(() {
      if (_counts[i] == 0) _startedAt[i] = now;
      started = _startedAt[i] ?? now;
      _counts[i] = _counts[i] + 1;
      if (_counts[i] >= required) completedNow = true;
    });
    if (completedNow && (!useWindows || window != null)) {
      final service = widget.progressService;
      final category = _eventCategory;
      if (service != null && category != null) {
        final key = widget.progressKey;
        final prayerPrefix =
            widget.progressCategory == AdhkarCategoryId.afterPrayer
            ? (window?.prayerKey ??
                  (key != null && key.startsWith('after_prayer:')
                      ? key.substring('after_prayer:'.length)
                      : null))
            : null;
        service.recordItemCompleted(
          AdhkarItemEvent(
            category: category,
            itemId: prayerPrefix == null
                ? widget.items[i].id
                : '$prayerPrefix:${widget.items[i].id}',
            repeat: widget.items[i].repeat,
            totalItems: widget.items.length,
            startedAt: started,
            completedAt: now,
          ),
        );
      }
    }
    final nowGroupComplete =
        widget.items.isNotEmpty && _completed == widget.items.length;
    if (!wasGroupComplete &&
        nowGroupComplete &&
        (!useWindows || window != null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _celebrateGroup();
      });
    }
    if (!useWindows || window != null) _persistProgress(window);
  }

  void _celebrateGroup() {
    final l10n = AppLocalizations.of(context);
    KhatwaCelebration.show(
      context,
      title: l10n.adhkarGroupDoneTitle,
      detail: l10n.adhkarGroupDoneDetail,
      icon: Lu.sparkles,
      tone: FxTone.gold,
      duration: const Duration(milliseconds: 2200),
    );
  }

  void _persistProgress([AdhkarWindow? window]) {
    final service = widget.progressService;
    final key = window?.progressKey ?? _localCategoryKey;
    if (service == null || key == null) return;
    final counts = <String, int>{};
    for (var i = 0; i < widget.items.length; i++) {
      if (_counts[i] > 0) counts[widget.items[i].id] = _counts[i];
    }
    unawaited(
      service.saveProgress(
        day: window?.anchorDay ?? _progressDay,
        category: key,
        counts: counts,
        completedCount: _completed,
        totalCount: widget.items.length,
      ),
    );
  }

  Future<void> _share(int i) async {
    final item = widget.items[i];
    final handler = widget.onShareImage;
    if (handler != null) {
      await handler(item);
      return;
    }
    final p = AdhkarPalette.fromTokens(KhatwaTokens.of(context));
    final appName = AppLocalizations.of(context).appTitle;
    final ok = await AdhkarCardShare.share(
      item: item,
      palette: p,
      variant: widget.variant,
      appName: appName,
      title: widget.title,
      fontFamily: _fontFamily,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'تعذّر تجهيز صورة الذكر — حاول مرة أخرى',
              textDirection: TextDirection.rtl,
            ),
            duration: Duration(seconds: 2),
          ),
        );
    }
  }

  void _changeFont(double delta) => setState(
    () => _fontSize = (_fontSize + delta).clamp(
      AdhkarStyles.minFontSize,
      AdhkarStyles.maxFontSize,
    ),
  );

  void _changeFontFamily(String family) {
    final option = adhkarFontOptionFor(family);
    setState(() => _fontFamily = option.family);
    final service = widget.progressService;
    if (service != null) {
      unawaited(service.saveFontFamily(option.family));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AdhkarPalette.fromTokens(KhatwaTokens.of(context));
    final overlay = AdhkarPalette.overlay;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: p.background,
        body: Stack(
          children: [
            Positioned.fill(
              child: CustomScrollView(
                key: const ValueKey('adhkar_scroll'),
                physics: const ClampingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: widget.plainHeader
                        ? DuaScreenHeader(
                            title: widget.title,
                            subtitle: widget.subtitle,
                            onBack: () => Navigator.maybePop(context),
                          )
                        : AdhkarHeader(
                            title: widget.title,
                            subtitle: widget.subtitle,
                            imageAsset: widget.headerImageAsset,
                            palette: overlay,
                            onBack: () => Navigator.maybePop(context),
                          ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AdhkarStyles.screenHPadding,
                      12,
                      AdhkarStyles.screenHPadding,
                      174,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, i) => Padding(
                          padding: EdgeInsets.only(
                            bottom: i == widget.items.length - 1
                                ? 0
                                : AdhkarStyles.cardGap,
                          ),
                          child: AdhkarCard(
                            item: widget.items[i],
                            count: _counts[i],
                            fontSize: _fontSize,
                            fontFamily: _fontFamily,
                            palette: p,
                            variant: widget.variant,
                            onRepeat: () => _repeat(i),
                            onShare: () => unawaited(_share(i)),
                          ),
                        ),
                        childCount: widget.items.length,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: bottomInset + 12,
              child: _floatingBar(p),
            ),
          ],
        ),
      ),
    );
  }

  Widget _floatingBar(AdhkarPalette p) {
    final progress = OverallProgress(
      completed: _completed,
      total: widget.items.length,
      palette: p,
    );
    final font = FontSizeControls(
      palette: p,
      onIncrease: () => _changeFont(AdhkarStyles.fontStep),
      onDecrease: () => _changeFont(-AdhkarStyles.fontStep),
      canIncrease: _fontSize < AdhkarStyles.maxFontSize,
      canDecrease: _fontSize > AdhkarStyles.minFontSize,
    );
    final fontButton = AdhkarFontButton(
      palette: p,
      family: _fontFamily,
      onTap: () => unawaited(
        showAdhkarFontPicker(
          context,
          selected: _fontFamily,
          onSelected: _changeFontFamily,
        ),
      ),
    );
    return Container(
      key: const ValueKey('adhkar_floating_bar'),
      decoration: BoxDecoration(
        color: p.barSurface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: p.divider),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: p.shadow,
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          progress,
          const SizedBox(height: 10),
          Row(
            textDirection: TextDirection.rtl,
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: fontButton,
                ),
              ),
              Container(
                width: 1,
                height: 34,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                color: p.divider,
              ),
              font,
            ],
          ),
        ],
      ),
    );
  }
}
