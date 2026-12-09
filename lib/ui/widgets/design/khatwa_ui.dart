// Arabic UI copy and long layout expressions exceed 80 columns by design,
// and closure parameter types are inferred from the provider types.
// ignore_for_file: lines_longer_than_80_chars, avoid_types_on_closure_parameters, cascade_invocations
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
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

/// A group tile: gradient (or photo) with the group's icon.
class CoverTile extends StatelessWidget {
  /// Creates a cover tile.
  const CoverTile({
    required this.color,
    this.icon,
    this.size = 46,
    this.radius = 14,
    this.imageUrl,
    super.key,
  });

  /// Gradient index.
  final int color;

  /// Optional Lucide glyph (when there is no photo).
  final IconData? icon;

  /// Square size.
  final double size;

  /// Corner radius.
  final double radius;

  /// Optional photo.
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final hasPhoto = imageUrl != null && imageUrl!.isNotEmpty;
    return Container(
      width: size.w,
      height: size.w,
      decoration: BoxDecoration(
        gradient: hasPhoto ? null : Covers.gradient(color),
        image: hasPhoto
            ? DecorationImage(image: NetworkImage(imageUrl!), fit: BoxFit.cover)
            : null,
        borderRadius: BorderRadius.circular(radius.r),
      ),
      child: hasPhoto
          ? null
          : Icon(icon ?? Lu.users, size: size.w * 0.5, color: Colors.white),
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
    super.key,
  });

  /// The member's name (first letter is drawn).
  final String name;

  /// Colour index into [Covers.avatars].
  final int color;

  /// Diameter.
  final double size;

  /// Optional ring.
  final BoxBorder? border;

  @override
  Widget build(BuildContext context) {
    final letter = name.isEmpty
        ? '؟'
        : String.fromCharCode(name.trim().runes.first);
    return Container(
      width: size.w,
      height: size.w,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Covers.avatars[color % Covers.avatars.length],
        shape: BoxShape.circle,
        border: border,
      ),
      child: Text(
        letter,
        style: TextStyle(
          fontSize: size.w * 0.43,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          height: 1,
        ),
      ),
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

    return Semantics(
      button: true,
      enabled: widget.onPressed != null,
      child: GestureDetector(
        onTapDown: widget.onPressed == null
            ? null
            : (_) => setState(() => _pressed = true),
        onTapUp: widget.onPressed == null
            ? null
            : (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _pressed ? KhatwaMotion.pressScaleButton : 1,
          duration: KhatwaMotion.press,
          child: AnimatedOpacity(
            opacity: widget.onPressed == null ? 0.55 : 1,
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
                      widget.label,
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
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: fg,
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
class SegTabs extends StatelessWidget {
  /// Creates a segmented control.
  const SegTabs({
    required this.labels,
    required this.index,
    required this.onChanged,
    this.icons,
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

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(KhatwaRadii.chip.r),
      ),
      child: Row(
        children: <Widget>[
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: KhatwaMotion.control,
                  constraints: BoxConstraints(minHeight: 42.h),
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 8.h),
                  decoration: BoxDecoration(
                    color: i == index ? t.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(11.r),
                    boxShadow: i == index
                        ? <BoxShadow>[
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (icons != null) ...<Widget>[
                        Icon(
                          icons![i],
                          size: 17.w,
                          color: i == index ? t.pri : t.muted,
                        ),
                        SizedBox(width: 6.w),
                      ],
                      Flexible(
                        child: Text(
                          labels[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w700,
                            color: i == index ? t.pri : t.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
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
