import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The gradient covers the prototype paints for group tiles and avatars.
abstract final class Covers {
  const Covers._();

  /// Eight gradients, in the prototype's order.
  static const List<List<Color>> all = <List<Color>>[
    <Color>[Color(0xFF12705F), Color(0xFF0A3A33)],
    <Color>[Color(0xFFC08A2E), Color(0xFF8A5E14)],
    <Color>[Color(0xFF2F6FA3), Color(0xFF1D4D78)],
    <Color>[Color(0xFFB5651D), Color(0xFF7A4210)],
    <Color>[Color(0xFF7C5CBF), Color(0xFF4C3480)],
    <Color>[Color(0xFFC0455E), Color(0xFF7E2438)],
    <Color>[Color(0xFF2E8B6E), Color(0xFF14532D)],
    <Color>[Color(0xFF475569), Color(0xFF1E293B)],
  ];

  /// Solid avatar colours, in the prototype's member order.
  static const List<Color> avatars = <Color>[
    Color(0xFF0B6B52),
    Color(0xFF12A37F),
    Color(0xFFB8892E),
    Color(0xFF0E7490),
    Color(0xFF6D5A8F),
    Color(0xFFA34A6B),
    Color(0xFFB45309),
    Color(0xFF334155),
  ];

  /// The gradient at [index], wrapping.
  static LinearGradient gradient(int index) {
    final pair = all[index % all.length];
    return LinearGradient(
      begin: AlignmentDirectional.topStart,
      end: AlignmentDirectional.bottomEnd,
      colors: pair,
    );
  }
}

/// The design's hero surface: deep emerald gradient with the soft ring in the
/// corner (`linear-gradient(160deg,var(--hero),#0a3a33)` + the 26px ring).
class HeroCard extends StatelessWidget {
  /// Creates a hero card.
  const HeroCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.margin,
    super.key,
  });

  /// The content.
  final Widget child;

  /// Inner padding.
  final EdgeInsets padding;

  /// Corner radius.
  final double radius;

  /// Outer margin.
  final EdgeInsets? margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: <Color>[Color(0xFF0E4F45), Color(0xFF0A3A33)],
        ),
        borderRadius: BorderRadius.circular(radius.r),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius.r),
        child: Stack(
          children: <Widget>[
            PositionedDirectional(
              end: -40.w,
              top: -40.w,
              child: Container(
                width: 150.w,
                height: 150.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                    width: 26.w,
                  ),
                ),
              ),
            ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
  }
}

/// A member avatar: a solid colour disc with the first letter.
class MemberAvatar extends StatelessWidget {
  /// Creates an avatar.
  const MemberAvatar({
    required this.name,
    required this.color,
    this.size = 44,
    this.border,
    this.imageUrl,
    super.key,
  });

  /// The member's name (first letter is drawn when there is no photo).
  final String name;

  /// Colour index into [Covers.avatars].
  final int color;

  /// Diameter.
  final double size;

  /// Optional ring.
  final BoxBorder? border;

  /// The member's stored photo, when they have one.
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    return KhatwaAvatar(
      name: name,
      size: size,
      imageUrl: imageUrl,
      border: border,
      backgroundColor: Covers.avatars[color % Covers.avatars.length],
    );
  }
}

/// The design's primary / gold / soft / ghost buttons.
enum KhatwaButtonKind {
  /// Flat emerald.
  primary,

  /// Gold, dark ink.
  gold,

  /// Soft emerald tint.
  soft,

  /// Card with a hairline.
  ghost,
}

/// A button with the design's radius, height and press scale.
class KhatwaButton extends StatefulWidget {
  /// Creates a button.
  const KhatwaButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.kind = KhatwaButtonKind.primary,
    this.expand = false,
    this.height = 52,
    this.fontSize = 14,
    this.foreground,
    this.background,
    this.busy = false,
    this.busyLabel,
    super.key,
  });

  /// The label.
  final String label;

  /// Action; null disables the button.
  final VoidCallback? onPressed;

  /// Optional leading glyph.
  final IconData? icon;

  /// Which treatment.
  final KhatwaButtonKind kind;

  /// Whether to fill the width.
  final bool expand;

  /// Minimum height.
  final double height;

  /// Label size.
  final double fontSize;

  /// Overrides the ink (used on the emerald hero).
  final Color? foreground;

  /// Overrides the fill (used for WhatsApp/Telegram in About).
  final Color? background;

  /// The action is with the server: the button is dead, and a spinner sits
  /// **inside it, at the same size** (the label stays laid out underneath, so
  /// the button can never change shape mid-tap). A second tap cannot get
  /// through, which is the client half of the double-tap guard.
  final bool busy;

  /// What the label becomes while [busy] (e.g. «جارٍ الحفظ…»). Defaults to the
  /// label itself, so a caller with nothing better to say keeps the wording.
  final String? busyLabel;

  @override
  State<KhatwaButton> createState() => _KhatwaButtonState();
}

class _KhatwaButtonState extends State<KhatwaButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final (Color bg, Color fg) = switch (widget.kind) {
      KhatwaButtonKind.primary => (t.pri, scheme.onPrimary),
      KhatwaButtonKind.gold => (t.gold, const Color(0xFF1B1405)),
      KhatwaButtonKind.soft => (t.soft, t.pri),
      KhatwaButtonKind.ghost => (t.card, t.ink),
    };
    final fill = widget.background ?? bg;
    final ink = widget.foreground ?? fg;
    final live = widget.onPressed != null && !widget.busy;

    return Semantics(
      button: true,
      enabled: live,
      child: GestureDetector(
        onTapDown: !live ? null : (_) => setState(() => _pressed = true),
        onTapUp: !live ? null : (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: live ? widget.onPressed : null,
        child: AnimatedScale(
          scale: _pressed ? KhatwaMotion.pressScaleButton : 1,
          duration: KhatwaMotion.press,
          child: AnimatedOpacity(
            opacity: widget.onPressed == null && !widget.busy ? 0.55 : 1,
            duration: KhatwaMotion.press,
            child: Container(
              width: widget.expand ? double.infinity : null,
              constraints: BoxConstraints(minHeight: widget.height.h),
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
                border: widget.kind == KhatwaButtonKind.ghost
                    ? Border.all(color: t.line)
                    : null,
              ),
              // Stack, not a swapped child: the label keeps its measured width
              // while the spinner sits on top, so the button's size is fixed.
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Opacity(
                    opacity: widget.busy ? 0 : 1,
                    child: Row(
                      mainAxisSize: widget.expand
                          ? MainAxisSize.max
                          : MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        if (widget.icon != null) ...<Widget>[
                          Icon(widget.icon, size: 17.w, color: ink),
                          SizedBox(width: 7.w),
                        ],
                        Flexible(
                          child: Text(
                            widget.busy
                                ? (widget.busyLabel ?? widget.label)
                                : widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: widget.fontSize.sp,
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.busy)
                    // White on the emerald fill, the design's own onPrimary.
                    KhatwaSpinner(size: 18.w, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The design's pill chip (`.chip`): soft by default, emerald when selected.
class KhatwaChip extends StatelessWidget {
  /// Creates a chip.
  const KhatwaChip({
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    super.key,
  });

  /// Label.
  final String label;

  /// Selected state.
  final bool selected;

  /// Action.
  final VoidCallback? onTap;

  /// Optional glyph.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.onPrimary : t.pri;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: 44.h),
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 9.h),
        decoration: BoxDecoration(
          color: selected ? t.pri : t.soft,
          borderRadius: BorderRadius.circular(KhatwaRadii.chip.r),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 16.w, color: fg),
              SizedBox(width: 6.w),
            ],
            // A label longer than the room a `Wrap` leaves cannot paint the
            // overflow stripes: it shrinks and ellipsises instead. With the
            // room it needs, nothing changes.
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A section label above a row group (`.set-label`).
class SetLabel extends StatelessWidget {
  /// Creates a section label.
  const SetLabel(this.text, {super.key});

  /// The label text.
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: 18.h,
        start: 4.w,
        end: 4.w,
        bottom: 7.h,
      ),
      child: Text(text, style: KhatwaText.sectionLabel(t.muted)),
    );
  }
}

/// A bordered, clipped group of rows (`.rows`).
class RowsCard extends StatelessWidget {
  /// Creates a row group.
  const RowsCard({required this.children, super.key});

  /// The rows.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (var i = 0; i < children.length; i++) ...<Widget>[
              children[i],
              if (i != children.length - 1) Divider(height: 1, color: t.line),
            ],
          ],
        ),
      ),
    );
  }
}

/// The tint of an icon tile (`.sic` tones). On dark the design flattens every
/// tone to the soft emerald, so gold/blue/rose only differ in light mode.
enum TileTone {
  /// Emerald on the soft tint.
  emerald,

  /// Gold on the soft gold tint.
  gold,

  /// A calm blue.
  blue,

  /// A warm rose.
  rose,

  /// Destructive actions.
  danger,
}

/// A 34×34 rounded icon tile (`.sic`).
class IconTile extends StatelessWidget {
  /// Creates an icon tile.
  const IconTile({
    required this.icon,
    this.tone = TileTone.emerald,
    this.size = 34,
    super.key,
  });

  /// The Lucide glyph.
  final IconData icon;

  /// Which tint.
  final TileTone tone;

  /// Square size.
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final (Color bg, Color fg) = t.isDark
        ? (t.soft, tone == TileTone.danger ? const Color(0xFFE08A82) : t.pri)
        : switch (tone) {
            TileTone.emerald => (t.soft, t.pri),
            TileTone.gold => (t.goldSoft, t.goldText),
            TileTone.blue => (t.sicBlueBg, t.sicBlueFg),
            TileTone.rose => (t.sicRoseBg, t.sicRoseFg),
            TileTone.danger => (t.sicRoseBg, t.danger),
          };
    return Container(
      width: size.w,
      height: size.w,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10.r),
      ),
      child: Icon(icon, size: size.w * 0.53, color: fg),
    );
  }
}

/// The small trailing value pill (`.set-value`).
class ValuePill extends StatelessWidget {
  /// Creates a value pill.
  const ValuePill(this.value, {super.key});

  /// What to show.
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
      ),
      child: Text(value, style: KhatwaText.rowValue(t.muted)),
    );
  }
}

/// The gold "جديد" badge (`.update-badge`).
class NewBadge extends StatelessWidget {
  /// Creates the badge.
  const NewBadge(this.label, {super.key});

  /// Badge text.
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: t.gold,
        borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.sp,
          fontWeight: FontWeight.w800,
          color: const Color(0xFF231A05),
        ),
      ),
    );
  }
}

/// One setting row (`.setrow`).
class SettingRow extends StatelessWidget {
  /// Creates a setting row.
  const SettingRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.onLongPress,
    this.tone = TileTone.emerald,
    this.trailing,
    this.value,
    this.showChevron = false,
    this.danger = false,
    super.key,
  });

  /// The Lucide glyph.
  final IconData icon;

  /// Title.
  final String title;

  /// Second line.
  final String? subtitle;

  /// Tap handler.
  final VoidCallback? onTap;

  /// Long-press handler.
  final VoidCallback? onLongPress;

  /// Tile tint.
  final TileTone tone;

  /// Custom trailing widget.
  final Widget? trailing;

  /// Trailing value pill.
  final String? value;

  /// Whether to draw the forward chevron.
  final bool showChevron;

  /// Destructive styling.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        splashColor: Colors.transparent,
        highlightColor: t.soft.withValues(alpha: 0.7),
        child: Container(
          constraints: BoxConstraints(minHeight: 58.h),
          padding: EdgeInsets.symmetric(horizontal: 13.w, vertical: 11.h),
          child: Row(
            children: <Widget>[
              IconTile(icon: icon, tone: danger ? TileTone.danger : tone),
              SizedBox(width: 11.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w700,
                        color: danger ? t.danger : t.ink,
                      ),
                    ),
                    if (subtitle != null) ...<Widget>[
                      SizedBox(height: 1.h),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.rowSub(t.muted),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else ...<Widget>[
                if (value != null) ...<Widget>[
                  SizedBox(width: 8.w),
                  ValuePill(value!),
                ],
                if (showChevron) ...<Widget>[
                  SizedBox(width: 6.w),
                  Icon(Lu.chevronLeft, size: 16.w, color: t.muted),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A quiet card surface (`.card`).
class KhatwaCard extends StatelessWidget {
  /// Creates a card.
  const KhatwaCard({
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin,
    super.key,
  });

  /// Content.
  final Widget child;

  /// Padding.
  final EdgeInsets padding;

  /// Outer margin.
  final EdgeInsets? margin;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: t.card,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(KhatwaRadii.card.r),
      ),
      child: child,
    );
  }
}

/// A segmented control (`.seg` / `.gtabs`).
///
/// The selected state is a SINGLE thumb that slides between the
/// segments — never a per-chip fill that snaps — while every label's
/// colour cross-fades (`Color.lerp`) over the same 200 ms strong
/// ease-out curve. The thumb is painted *below* the labels so the
/// per-segment `InkWell` ripple still lands at the touch point.
///
/// Every visual is overridable ([trackColor], [trackRadius], [gap],
/// [minHeight], [thumbColor], [thumbRadius], [thumbShadow],
/// [segmentColor], [selectedColor], [unselectedColor], [labelStyle],
/// [iconSize]) so each call site keeps its exact geometry and colours;
/// the defaults are the original `.seg` look (soft track, card thumb,
/// 11 px chip radius, 42 px min-height).
class SegTabs extends StatelessWidget {
  /// Creates a segmented control.
  const SegTabs({
    required this.labels,
    required this.index,
    required this.onChanged,
    this.icons,
    this.trackColor,
    this.trackBorder,
    this.trackRadius = KhatwaRadii.chip,
    this.padding = 4,
    this.gap = 0,
    this.minHeight = 42,
    this.thumbColor,
    this.thumbRadius = 11,
    this.thumbShadow,
    this.segmentColor,
    this.selectedColor,
    this.unselectedColor,
    this.labelStyle,
    this.iconSize = 17,
    this.pressScale,
    super.key,
  });

  /// The labels.
  final List<String> labels;

  /// Selected index.
  final int index;

  /// Selection callback.
  final ValueChanged<int> onChanged;

  /// Optional glyphs, one per label.
  final List<IconData>? icons;

  /// Track fill; defaults to the token soft tint. Pass
  /// `Colors.transparent` for a track-less control (chips only).
  final Color? trackColor;

  /// Optional track border (the group tab row has one).
  final BoxBorder? trackBorder;

  /// Track corner radius.
  final double trackRadius;

  /// Track inner padding.
  final double padding;

  /// Gap between segments.
  final double gap;

  /// Minimum segment height.
  final double minHeight;

  /// Sliding thumb fill; defaults to the card token.
  final Color? thumbColor;

  /// Thumb (and segment) corner radius.
  final double thumbRadius;

  /// Thumb shadow; defaults to the soft 4 px drop.
  final List<BoxShadow>? thumbShadow;

  /// Unselected segment fill (e.g. the filter chips' soft pill).
  /// `null` leaves the segment transparent.
  final Color? segmentColor;

  /// Selected label colour.
  final Color? selectedColor;

  /// Unselected label colour.
  final Color? unselectedColor;

  /// Base label style; its colour is replaced by the animated one.
  final TextStyle? labelStyle;

  /// Glyph size.
  final double iconSize;

  /// When set, each label gets the shared press-scale feedback.
  final double? pressScale;

  static const Curve _ease = Cubic(0.23, 1, 0.32, 1);

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final count = labels.length;
    final active = count == 0 ? 0 : index.clamp(0, count - 1);
    // A filled thumb must never hide its own label. A caller that passes a
    // [thumbColor] without a [selectedColor] used to fall back to `t.pri` —
    // the very emerald the ranking chips fill their thumb with, so the
    // selected label was emerald on emerald and unreadable in both themes.
    // The fallback is now derived from the thumb itself: white on the deep
    // emerald, the deep brand green on the light one.
    final onColor =
        selectedColor ??
        (thumbColor == null
            ? t.pri
            : ThemeData.estimateBrightnessForColor(thumbColor!) ==
                  Brightness.light
            ? t.hero
            : Colors.white);
    final offColor = unselectedColor ?? t.muted;
    final thumb = thumbColor ?? t.card;
    final shadow =
        thumbShadow ??
        <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ];
    final base =
        labelStyle ?? TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w700);
    return Container(
      padding: EdgeInsets.all(padding.w),
      decoration: BoxDecoration(
        color: trackColor ?? t.soft,
        border: trackBorder,
        borderRadius: BorderRadius.circular(trackRadius.r),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final g = gap.w;
          final width = count == 0
              ? 0.0
              : (constraints.maxWidth - g * (count - 1)) / count;
          return Stack(
            // The thumb shadow may spill past the track on purpose
            // (the stats pill's 8 px blur) — never clip it.
            clipBehavior: Clip.none,
            children: <Widget>[
              if (segmentColor != null)
                for (var i = 0; i < count; i++)
                  PositionedDirectional(
                    start: i * (width + g),
                    top: 0,
                    width: width,
                    height: minHeight.h,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: segmentColor,
                        borderRadius: BorderRadius.circular(thumbRadius.r),
                      ),
                    ),
                  ),
              AnimatedPositionedDirectional(
                duration: KhatwaMotion.control,
                curve: _ease,
                start: active * (width + g),
                top: 0,
                width: width,
                height: minHeight.h,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: thumb,
                    borderRadius: BorderRadius.circular(thumbRadius.r),
                    boxShadow: shadow,
                  ),
                ),
              ),
              Row(
                children: <Widget>[
                  for (var i = 0; i < count; i++) ...<Widget>[
                    if (i > 0) SizedBox(width: g),
                    Expanded(
                      child: _segment(
                        i,
                        active: i == active,
                        base: base,
                        onColor: onColor,
                        offColor: offColor,
                        accent: t.pri,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _segment(
    int i, {
    required bool active,
    required TextStyle base,
    required Color onColor,
    required Color offColor,
    required Color accent,
  }) {
    Widget label = TweenAnimationBuilder<double>(
      tween: Tween<double>(end: active ? 1 : 0),
      duration: KhatwaMotion.control,
      curve: _ease,
      builder: (context, value, _) {
        final color = Color.lerp(offColor, onColor, value)!;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (icons != null) ...<Widget>[
              Icon(icons![i], size: iconSize.w, color: color),
              SizedBox(width: 6.w),
            ],
            Flexible(
              child: Text(
                labels[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: base.copyWith(color: color),
              ),
            ),
          ],
        );
      },
    );
    if (pressScale != null) {
      label = KhatwaPressScale(pressedScale: pressScale!, child: label);
    }
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => onChanged(i),
        borderRadius: BorderRadius.circular(thumbRadius.r),
        splashColor: accent.withValues(alpha: 0.10),
        highlightColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight.h),
          child: Center(child: label),
        ),
      ),
    );
  }
}

/// The bid chip: gold with a check when finished, dashed with a clock pending.
class BidBadge extends StatelessWidget {
  /// Creates a bid badge.
  const BidBadge({required this.pages, required this.done, super.key});

  /// Bid pages.
  final int pages;

  /// Whether the bid is finished.
  final bool done;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    if (pages <= 0) return const SizedBox.shrink();
    return Container(
      margin: EdgeInsetsDirectional.only(start: 6.w),
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 2.5.h),
      decoration: BoxDecoration(
        gradient: done
            ? const LinearGradient(
                colors: <Color>[Color(0xFFE7C26E), Color(0xFFC08A2E)],
              )
            : null,
        border: done ? null : Border.all(color: t.gold, width: 1.5),
        borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            done ? Lu.gavel : Lu.clock,
            size: 12.w,
            color: done ? const Color(0xFF3D2C05) : t.goldText,
          ),
          SizedBox(width: 3.w),
          Text(
            '+$pages',
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: FontWeight.w800,
              color: done ? const Color(0xFF3D2C05) : t.goldText,
            ),
          ),
          if (done) ...<Widget>[
            SizedBox(width: 2.w),
            Icon(Lu.check, size: 11.w, color: const Color(0xFF3D2C05)),
          ],
        ],
      ),
    );
  }
}

/// The small "مشرف" chip.
class RoleChip extends StatelessWidget {
  /// Creates a role chip.
  const RoleChip({this.label = 'مشرف', this.muted = false, super.key});

  /// The label.
  final String label;

  /// Whether to draw the muted (member) variant.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      margin: EdgeInsetsDirectional.only(start: 6.w),
      padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 3.h),
      decoration: BoxDecoration(
        color: muted ? t.soft : t.goldSoft,
        borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5.sp,
          fontWeight: FontWeight.w800,
          color: muted ? t.muted : t.goldText,
        ),
      ),
    );
  }
}

/// The count/status tag at the end of a group row (`.tag`).
class Tag extends StatelessWidget {
  /// Creates a tag.
  const Tag({required this.label, this.gold = false, super.key});

  /// Text.
  final String label;

  /// Whether to use the gold tint.
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 3.h),
      decoration: BoxDecoration(
        color: gold ? t.goldSoft : t.soft,
        borderRadius: BorderRadius.circular(KhatwaRadii.pill.r),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5.sp,
          fontWeight: FontWeight.w600,
          color: gold ? t.goldText : t.pri,
        ),
      ),
    );
  }
}

/// The screen's scroll padding, matching `.view` (16px sides, 122px bottom).
EdgeInsetsDirectional viewPadding() =>
    EdgeInsetsDirectional.only(top: 6.h, start: 16.w, end: 16.w, bottom: 122.h);

/// The sub-screen's padding (`.view.sub`: 34px bottom, no floating bar).
EdgeInsetsDirectional subPadding() =>
    EdgeInsetsDirectional.only(top: 6.h, start: 16.w, end: 16.w, bottom: 34.h);

/// The design's sub-screen header: a round back button, the screen's title and
/// an optional quiet line under it (`.view.sub` head).
///
/// Shared so every pushed settings screen opens the same way instead of each
/// drawing its own circle and chevron.
class SubHeader extends StatelessWidget {
  /// Creates a sub-screen header.
  const SubHeader({required this.title, this.subtitle, super.key});

  /// The screen's title.
  final String title;

  /// One quiet line under the title, when the screen needs one.
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final line = subtitle;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 2.h),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 44.w,
            height: 44.w,
            child: Material(
              color: t.card,
              shape: CircleBorder(side: BorderSide(color: t.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(context).maybePop(),
                child: Icon(Lu.chevronRight, size: 22.w, color: t.ink),
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(title, style: KhatwaText.screenTitle(t.ink)),
                if (line != null) ...<Widget>[
                  SizedBox(height: 2.h),
                  Text(line, style: KhatwaText.screenSub(t.muted)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
