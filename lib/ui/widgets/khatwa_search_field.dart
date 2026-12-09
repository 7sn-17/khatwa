import 'package:khatwa/core/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// THE one shared search field for the whole app — HTML `.searchbox`
/// (flex row, `align-items:center`, card background, 1px line border).
///
/// Every search box in the app must use this widget instead of building
/// its own TextField: Groups, Group Log, Mushaf surah search, and any
/// future search. That is how the icon and the hint stay on exactly
/// the same midline everywhere, in light and dark mode.
///
/// Alignment, measured with a probe golden (ink centre vs box centre,
/// logical px) — do not "fix" it per screen again:
/// * a plain single-line TextField in a fixed-height box renders its
///   hint ~9px too HIGH, even with `textAlignVertical.center`
///   (`isDense` makes it worse) — that was the Group Log bug;
/// * `expands: true` + `maxLines: null` + `textAlignVertical.center`
///   + zero horizontal padding puts the line box exactly on the
///   midline; the Arabic hint ink then sits ~2px low (dots below the
///   baseline), so a 4px bottom content padding lifts it back onto
///   the icon's midline (measured in the probe golden, both sizes:
///   text +0.25px, icon 0.0px). A top:8, which another agent tried,
///   pushes the hint +5px too LOW — measured, not guessed.
/// * an asymmetric TOP padding shifts the hint DOWN (a top:6 once
///   pushed the Groups hint ~4px too low) — never add one.
class KhatwaSearchField extends StatelessWidget {
  const KhatwaSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.onChanged,
    this.fontSize = 14.5,
    this.fieldHeight = 46,
    this.borderRadius = 14,
    this.horizontalPadding = 16,
    this.showClearButton = false,
    this.textInputAction = TextInputAction.done,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;

  /// HTML `.searchbox input` font size: 14.5px, Group Log 13.5px.
  final double fontSize;

  /// HTML `.searchbox input` min-height: 46px, Group Log 42px.
  final double fieldHeight;

  /// HTML `.searchbox` radius: 14px, Mushaf 16px.
  final double borderRadius;

  final double horizontalPadding;
  final bool showClearButton;
  final TextInputAction textInputAction;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 4),
      // Transparent Material around the whole row: both the
      // TextField and the clear button's InkWell require a Material
      // ancestor, and some hosts pump the bare screen (no Scaffold)
      // — Groups interaction tests do. Transparent, so the golden
      // pixels do not change.
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          children: <Widget>[
            Icon(LucideIcons.search, size: 17, color: muted),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: fieldHeight,
                child: TextField(
                  controller: controller,
                  onChanged: onChanged,
                  textInputAction: textInputAction,
                  textAlignVertical: TextAlignVertical.center,
                  expands: true,
                  maxLines: null,
                  cursorColor: pri,
                  style: TextStyle(
                    fontSize: fontSize,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    // Lifts the Arabic hint ink onto the icon's
                    // midline; see the class doc. Never a top padding.
                    contentPadding: const EdgeInsets.only(bottom: 4),
                    hintText: hintText,
                    hintStyle: TextStyle(
                      fontSize: fontSize,
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
              ),
            ),
            if (showClearButton)
              ListenableBuilder(
                listenable: controller,
                builder: (context, child) {
                  if (controller.text.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () {
                          controller.clear();
                          onChanged?.call('');
                        },
                        borderRadius: BorderRadius.circular(999),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(LucideIcons.x, size: 18, color: muted),
                        ),
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
