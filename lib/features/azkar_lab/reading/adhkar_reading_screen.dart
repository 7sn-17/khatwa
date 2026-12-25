import 'dart:async';

import 'package:flutter/services.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_assets.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_card.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_header.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_share_image.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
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
    this.onShareImage,
    this.progressService,
    this.progressCategory,
    this.progressKey,
    this.progressDay,
  });

  final String title;
  final String? subtitle;
  final List<AdhkarItem> items;
  final AdhkarVariant variant;
  final String headerImageAsset;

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

  @override
  State<AdhkarReadingScreen> createState() => _AdhkarReadingScreenState();
}

class _AdhkarReadingScreenState extends State<AdhkarReadingScreen> {
  late List<int> _counts;
  late List<DateTime?> _startedAt;
  late final DateTime _progressDay;
  double _fontSize = AdhkarStyles.defaultFontSize;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    _counts = List<int>.filled(widget.items.length, 0);
    _startedAt = List<DateTime?>.filled(widget.items.length, null);
    _progressDay = widget.progressDay ?? DateTime.now();
    final service = widget.progressService;
    final key = _localCategoryKey;
    if (service != null && key != null) {
      final saved = service.progressFor(_progressDay, key);
      for (var i = 0; i < widget.items.length; i++) {
        final item = widget.items[i];
        final value = saved.counts[item.id] ?? 0;
        _counts[i] = value <= 0
            ? 0
            : value >= item.repeat
            ? item.repeat
            : value;
      }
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
      unawaited(
        precacheImage(
          ResizeImage(AssetImage(widget.headerImageAsset), width: width),
          context,
        ),
      );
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
    unawaited(HapticFeedback.selectionClick());
    final now = DateTime.now();
    final wasGroupComplete =
        widget.items.isNotEmpty && _completed == widget.items.length;
    var completedNow = false;
    var started = now;
    setState(() {
      final required = widget.items[i].repeat;
      if (_counts[i] >= required) {
        _counts[i] = 0;
        _startedAt[i] = null;
      } else {
        if (_counts[i] == 0) {
          _startedAt[i] = now;
        }
        started = _startedAt[i] ?? now;
        _counts[i] = _counts[i] + 1;
        if (_counts[i] >= required) completedNow = true;
      }
    });
    if (completedNow) {
      final service = widget.progressService;
      final category = _eventCategory;
      if (service != null && category != null) {
        service.recordItemCompleted(
          AdhkarItemEvent(
            category: category,
            itemId: widget.items[i].id,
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
    if (!wasGroupComplete && nowGroupComplete) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _celebrateGroup();
      });
    }
    _persistProgress();
  }

  void _celebrateGroup() {
    final l10n = AppLocalizations.of(context);
    KhatwaCelebration.show(
      context,
      title: l10n.adhkarGroupDoneTitle,
      detail: l10n.adhkarGroupDoneDetail,
      icon: Lu.sparkles,
      tone: FxTone.gold,
      confetti: true,
      duration: const Duration(milliseconds: 2200),
    );
  }

  void _persistProgress() {
    final service = widget.progressService;
    final key = _localCategoryKey;
    if (service == null || key == null) return;
    final counts = <String, int>{};
    for (var i = 0; i < widget.items.length; i++) {
      if (_counts[i] > 0) counts[widget.items[i].id] = _counts[i];
    }
    unawaited(
      service.saveProgress(
        day: _progressDay,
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
                    child: AdhkarHeader(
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
                      118,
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
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 330) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [progress, const SizedBox(height: 10), font],
            );
          }
          return Row(
            textDirection: TextDirection.rtl,
            children: [
              Expanded(child: progress),
              Container(
                width: 1,
                height: 38,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: p.divider,
              ),
              font,
            ],
          );
        },
      ),
    );
  }
}
