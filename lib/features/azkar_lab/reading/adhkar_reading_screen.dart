/// The Azkar Reading screen: one long page of remembrance cards, one global
/// font control, one progress bar, and no per-card numbering, paging or audio.
///
/// The screen owns only its own state — how many repetitions are left and the
/// chosen dhikr size. It reads no provider, touches no backend and is mounted
/// only from the lab.
library;

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_card.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_geometry.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_header.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/font_size_controls.dart';
import 'package:khatwa/features/azkar_lab/reading/overall_progress.dart';
import 'package:material_ui/material_ui.dart';

/// The reading screen.
class AdhkarReadingScreen extends StatefulWidget {
  /// Creates the reading screen.
  const AdhkarReadingScreen({
    required this.collection,
    this.headerImageAsset,
    this.onShareText,
    this.onBack,
    this.initialFontSize = AdhkarGeometry.fontDefault,
    super.key,
  });

  /// The collection to read.
  final AdhkarCollection collection;

  /// The collection's existing artwork, when there is one.
  final String? headerImageAsset;

  /// Shares one card's text. When `null`, the text is copied instead.
  final ValueChanged<String>? onShareText;

  /// Pops the reader. When `null`, the route's own back is used.
  final VoidCallback? onBack;

  /// The starting dhikr size.
  final double initialFontSize;

  @override
  State<AdhkarReadingScreen> createState() => _AdhkarReadingScreenState();
}

class _AdhkarReadingScreenState extends State<AdhkarReadingScreen> {
  late final Map<String, int> _remaining;
  late double _fontSize;

  @override
  void initState() {
    super.initState();
    _remaining = <String, int>{
      for (final item in widget.collection.items) item.id: item.repeat,
    };
    _fontSize = widget.initialFontSize
        .clamp(AdhkarGeometry.fontMin, AdhkarGeometry.fontMax)
        .toDouble();
  }

  int get _total => widget.collection.items.length;

  int get _done => widget.collection.items
      .where((item) => (_remaining[item.id] ?? 0) <= 0)
      .length;

  void _repeat(AdhkarItem item) {
    final current = _remaining[item.id] ?? 0;
    if (current <= 0) return;
    setState(() => _remaining[item.id] = current - 1);
  }

  Future<void> _share(AdhkarItem item) async {
    final onShare = widget.onShareText;
    if (onShare != null) {
      onShare(item.text);
      return;
    }
    await Clipboard.setData(ClipboardData(text: item.text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('نُسخ النص.')));
  }

  void _bump(double delta) {
    final next = (_fontSize + delta)
        .clamp(AdhkarGeometry.fontMin, AdhkarGeometry.fontMax)
        .toDouble();
    if (next == _fontSize) return;
    setState(() => _fontSize = next);
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final isNight = Theme.of(context).brightness == Brightness.dark;
    final items = widget.collection.items;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AdhkarColors.ground(t),
        body: Column(
          children: <Widget>[
            AdhkarHeader(
              title: widget.collection.title,
              subtitle: widget.collection.subtitle,
              imageAsset: widget.headerImageAsset,
              onBack: widget.onBack ?? () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  AdhkarGeometry.pageInset,
                  AdhkarGeometry.pageInset,
                  AdhkarGeometry.pageInset,
                  AdhkarGeometry.pageInset,
                ),
                itemCount: items.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: AdhkarGeometry.cardGap),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return AdhkarCard(
                    item: item,
                    remaining: _remaining[item.id] ?? 0,
                    fontSize: _fontSize,
                    isNight: isNight,
                    onRepeat: () => _repeat(item),
                    onShare: () => _share(item),
                  );
                },
              ),
            ),
            _BottomBar(
              fontSize: _fontSize,
              done: _done,
              total: _total,
              onDecrease: () => _bump(-AdhkarGeometry.fontStep),
              onIncrease: () => _bump(AdhkarGeometry.fontStep),
            ),
          ],
        ),
      ),
    );
  }
}

/// The fixed bottom bar: the one font control and the one progress bar.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.fontSize,
    required this.done,
    required this.total,
    required this.onDecrease,
    required this.onIncrease,
  });

  final double fontSize;
  final int done;
  final int total;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AdhkarColors.card(t),
        border: Border(top: BorderSide(color: AdhkarColors.divider(t))),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AdhkarGeometry.barHeight,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: <Widget>[
                FontSizeControls(
                  size: fontSize,
                  onDecrease: onDecrease,
                  onIncrease: onIncrease,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: OverallProgress(done: done, total: total),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
