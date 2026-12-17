import 'dart:async';

import 'package:flutter/services.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_assets.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_card.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_header.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/features/azkar_lab/reading/font_size_controls.dart';
import 'package:khatwa/features/azkar_lab/reading/overall_progress.dart';
import 'package:khatwa/features/azkar_lab/reading/preview_adhkar_data.dart';
import 'package:material_ui/material_ui.dart';

typedef AdhkarShareHandler = Future<void> Function(String text);

/// One long vertical reading page. Isolated preview state only.
class AdhkarReadingScreen extends StatefulWidget {
  const AdhkarReadingScreen({
    super.key,
    this.title = previewCollectionTitle,
    this.subtitle = previewCollectionSubtitle,
    this.items = previewAdhkar,
    this.variant = AdhkarVariant.day,
    this.headerImageAsset = AdhkarAssets.collectionPlaceholder,
    this.onShareText,
  });

  final String title;
  final String? subtitle;
  final List<AdhkarItem> items;
  final AdhkarVariant variant;
  final String headerImageAsset;

  /// Inject the app's real share implementation (e.g. share_plus).
  /// Default (no extra dependency): copies the card text to the clipboard.
  final AdhkarShareHandler? onShareText;

  @override
  State<AdhkarReadingScreen> createState() => _AdhkarReadingScreenState();
}

class _AdhkarReadingScreenState extends State<AdhkarReadingScreen> {
  late List<int> _remaining;
  double _fontSize = AdhkarStyles.defaultFontSize;

  @override
  void initState() {
    super.initState();
    _remaining = widget.items.map((e) => e.startRemaining).toList();
  }

  int get _completed => _remaining.where((r) => r == 0).length;

  void _repeat(int i) {
    if (_remaining[i] <= 0) return; // never negative
    unawaited(HapticFeedback.selectionClick());
    setState(() => _remaining[i] -= 1);
  }

  Future<void> _share(int i) async {
    // Share NEVER touches the repetition count.
    final text = widget.items[i].text;
    if (widget.onShareText != null) {
      await widget.onShareText!(text);
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'تم نسخ النص (معاينة المشاركة)',
            textDirection: TextDirection.rtl,
          ),
          duration: Duration(seconds: 1),
        ),
      );
  }

  void _changeFont(double delta) => setState(
    () => _fontSize = (_fontSize + delta).clamp(
      AdhkarStyles.minFontSize,
      AdhkarStyles.maxFontSize,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = AdhkarPalette.of(widget.variant);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: p.background,
        body: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                key: const ValueKey('adhkar_scroll'),
                physics: const ClampingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: AdhkarHeader(
                      title: widget.title,
                      subtitle: widget.subtitle,
                      imageAsset: widget.headerImageAsset,
                      palette: p,
                      onBack: () => unawaited(Navigator.maybePop(context)),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AdhkarStyles.screenHPadding,
                      4,
                      AdhkarStyles.screenHPadding,
                      16,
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
                            remaining: _remaining[i],
                            fontSize: _fontSize,
                            palette: p,
                            variant: widget.variant,
                            onRepeat: () => _repeat(i),
                            onShare: () => _share(i),
                          ),
                        ),
                        childCount: widget.items.length,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _bottomBar(p),
          ],
        ),
      ),
    );
  }

  /// Fixed (outside the scroll view, so it never covers content).
  Widget _bottomBar(AdhkarPalette p) {
    return Container(
      decoration: BoxDecoration(
        color: p.barSurface,
        border: Border(top: BorderSide(color: p.divider, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            textDirection: TextDirection.rtl,
            children: [
              Expanded(
                child: OverallProgress(
                  completed: _completed,
                  total: widget.items.length,
                  palette: p,
                ),
              ),
              Container(
                width: 1,
                height: 38,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                color: p.divider,
              ),
              FontSizeControls(
                palette: p,
                onIncrease: () => _changeFont(AdhkarStyles.fontStep),
                onDecrease: () => _changeFont(-AdhkarStyles.fontStep),
                canIncrease: _fontSize < AdhkarStyles.maxFontSize,
                canDecrease: _fontSize > AdhkarStyles.minFontSize,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
