import 'package:khatwa/features/azkar_lab/reading/adhkar_assets.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_completion_mark.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// One dhikr card: the ornate artwork, a small raised prefix, the centred
/// dhikr, its faded reference/note, a corner share button, and the floating
/// remaining-count pill attached under the card's bottom edge.
///
/// Tapping the card or the pill advances the count; the internal counter still
/// counts completed taps (0 → repeat), so persistence and server facts keep
/// their existing meaning while the member sees only the remaining number.
class AdhkarCard extends StatelessWidget {
  const AdhkarCard({
    super.key,
    required this.item,
    required this.count,
    required this.fontSize,
    required this.palette,
    required this.variant,
    required this.onRepeat,
    required this.onShare,
  });

  final AdhkarItem item;

  /// Completed taps for this item (0..[AdhkarItem.repeat]).
  final int count;

  final double fontSize;
  final AdhkarPalette palette;
  final AdhkarVariant variant;
  final VoidCallback onRepeat;
  final VoidCallback onShare;

  bool get completed => count >= item.repeat;

  int get remaining => (item.repeat - count).clamp(0, item.repeat);

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AdhkarStyles.cardRadius);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            _Pressable(
              onTap: onRepeat,
              child: Semantics(
                button: true,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOut,
                  decoration: BoxDecoration(
                    color: completed ? palette.cardCompleted : palette.card,
                    borderRadius: radius,
                    border: Border.all(
                      color: completed
                          ? palette.gold
                          : palette.goldHairline.withValues(alpha: 0.74),
                      width: AdhkarStyles.cardBorderWidth,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AdhkarStyles.cardRadius - 1,
                    ),
                    child: _body(context, completed),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              top: 8,
              start: 8,
              child: _ShareButton(
                itemId: item.id,
                palette: palette,
                onShare: onShare,
              ),
            ),
          ],
        ),
        Transform.translate(
          offset: const Offset(0, -10),
          child: _CountPill(
            key: ValueKey('repeat_${item.id}'),
            remaining: remaining,
            completed: completed,
            palette: palette,
            onTap: onRepeat,
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, bool completed) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final landH = w * AdhkarAssets.landscapeHeightRatio;
        final ornW = w * AdhkarAssets.ornamentWidthFactor;
        final prefix = item.prefix?.trim();
        final hasPrefix = prefix != null && prefix.isNotEmpty;
        final reference = item.reference?.trim();
        final hasReference = reference != null && reference.isNotEmpty;
        final note = item.note?.trim();
        final hasNote = note != null && note.isNotEmpty;
        final hasMeta = hasReference || hasNote;

        // Reserve the real height of a wrapped prefix (including the system
        // text scale) so it can sit near the top without ever overlapping the
        // dhikr below it.
        var prefixHeight = 0.0;
        if (hasPrefix) {
          final maxPrefixWidth = w > 56 ? w - 56 : 0.0;
          final painter = TextPainter(
            text: TextSpan(text: prefix!, style: AdhkarStyles.prefix(palette)),
            textDirection: TextDirection.rtl,
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(maxWidth: maxPrefixWidth);
          prefixHeight = painter.height;
        }
        final topInset = hasPrefix ? 16 + prefixHeight + 12 : 28.0;
        final bottomInset = landH * 0.36 + 20;

        return Stack(
          children: <Widget>[
            // Decorative layers: real PNG alpha, behind the text, unstretched.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Opacity(
                  opacity: completed ? 0.45 : 0.6,
                  child: Image.asset(
                    AdhkarAssets.landscape(variant),
                    fit: BoxFit.fitWidth,
                    cacheWidth: (w * dpr).round(),
                    alignment: Alignment.bottomCenter,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              width: ornW,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.85,
                  child: Image.asset(
                    AdhkarAssets.cornerOrnament(variant),
                    fit: BoxFit.fitWidth,
                    cacheWidth: (ornW * dpr).round(),
                    alignment: Alignment.topLeft,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            if (hasPrefix)
              Positioned(
                top: 16,
                left: 28,
                right: 28,
                child: Text(
                  prefix!,
                  key: ValueKey('prefix_${item.id}'),
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.rtl,
                  softWrap: true,
                  style: AdhkarStyles.prefix(palette),
                ),
              ),
            // Real Flutter text, perfectly centred in the body. The bottom
            // padding keeps it clear of the hills and the floating pill.
            Padding(
              padding: EdgeInsets.fromLTRB(24, topInset, 24, bottomInset),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: landH + 34),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        item.text,
                        key: ValueKey('text_${item.id}'),
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        softWrap: true,
                        style: AdhkarStyles.adhkarText(
                          palette,
                          fontSize: fontSize,
                          completed: completed,
                        ),
                      ),
                      if (hasMeta) ...<Widget>[
                        const SizedBox(height: 12),
                        if (hasReference)
                          Text(
                            reference!,
                            key: ValueKey('reference_${item.id}'),
                            textAlign: TextAlign.center,
                            textDirection: TextDirection.rtl,
                            softWrap: true,
                            style: AdhkarStyles.reference(palette),
                          ),
                        if (hasReference && hasNote) const SizedBox(height: 4),
                        if (hasNote)
                          Text(
                            note!,
                            key: ValueKey('note_${item.id}'),
                            textAlign: TextAlign.center,
                            textDirection: TextDirection.rtl,
                            softWrap: true,
                            style: AdhkarStyles.note(palette),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              top: 10,
              end: 10,
              child: AdhkarCompletionMark(palette: palette, visible: completed),
            ),
          ],
        );
      },
    );
  }
}

/// A subtle press scale shared by the card and its floating count pill.
/// Only a transform animates, so the press stays cheap at 90 fps.
class _Pressable extends StatefulWidget {
  const _Pressable({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.975 : 1,
        duration: const Duration(milliseconds: 150),
        curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// The small share control in the card's corner.
class _ShareButton extends StatelessWidget {
  const _ShareButton({
    required this.itemId,
    required this.palette,
    required this.onShare,
  });

  final String itemId;
  final AdhkarPalette palette;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: palette.card.withValues(alpha: 0.78),
      shape: CircleBorder(
        side: BorderSide(
          color: palette.goldHairline.withValues(alpha: 0.62),
          width: 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('share_$itemId'),
        customBorder: const CircleBorder(),
        onTap: onShare,
        splashColor: palette.gold.withValues(alpha: 40 / 255),
        highlightColor: palette.gold.withValues(alpha: 20 / 255),
        child: SizedBox(
          width: 30,
          height: 30,
          child: Icon(Lu.share2, size: 16, color: palette.softGold),
        ),
      ),
    );
  }
}

/// The floating remaining-count pill, slightly attached to the card's bottom
/// edge. It carries the remaining number alone — never a «تكرار» label or a
/// total. The number rolls to its new value on every decrement.
class _CountPill extends StatelessWidget {
  const _CountPill({
    super.key,
    required this.remaining,
    required this.completed,
    required this.palette,
    required this.onTap,
  });

  final int remaining;
  final bool completed;
  final AdhkarPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Pressable(
      onTap: onTap,
      child: Semantics(
        button: true,
        label: '$remaining',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          constraints: const BoxConstraints(minWidth: 58),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
          decoration: BoxDecoration(
            color: completed ? palette.gold : palette.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: completed
                  ? palette.gold
                  : palette.goldHairline.withValues(alpha: 0.82),
              width: 0.9,
            ),
            // A small, soft shadow so it stays attached to the card without
            // fighting the floating progress bar further down the screen.
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: palette.shadow.withValues(alpha: 0.10),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRect(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 190),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                final slide = Tween<Offset>(
                  begin: const Offset(0, -0.45),
                  end: Offset.zero,
                ).animate(animation);
                final scale = Tween<double>(
                  begin: 0.86,
                  end: 1,
                ).animate(animation);
                return SlideTransition(
                  position: slide,
                  child: FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: scale, child: child),
                  ),
                );
              },
              child: Text(
                '$remaining',
                key: ValueKey<int>(remaining),
                textAlign: TextAlign.center,
                style: AdhkarStyles.footerCount(palette).copyWith(
                  fontSize: 17,
                  color: completed ? palette.checkIcon : palette.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
