import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The shared building blocks of the approved design.
///
/// These are deliberately dumb: they read [KhatwaTokens] and never touch the
/// logic layer, so any screen can be rebuilt from them without changing a
/// single provider.

/// The tint of an icon tile (the design's `.sic` tones).
enum TileTone {
  /// Emerald on the soft emerald tint (the default).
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

/// A section label above a [RowsCard] (the design's `.set-label`).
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
        top: KhatwaSpace.labelTop.h,
        start: KhatwaSpace.labelX.w,
        end: KhatwaSpace.labelX.w,
        bottom: KhatwaSpace.labelBottom.h,
      ),
      child: Text(text, style: KhatwaText.sectionLabel(t.muted)),
    );
  }
}

/// A bordered, clipped group of rows (the design's `.rows`).
class RowsCard extends StatelessWidget {
  /// Creates a row group.
  const RowsCard({required this.children, super.key});

  /// The rows, separated by the design's hairline divider.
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

/// A 42×42 rounded icon tile (the design's `.sic`).
class IconTile extends StatelessWidget {
  /// Creates an icon tile.
  const IconTile({required this.icon, this.tone = TileTone.emerald, super.key});

  /// The Lucide glyph.
  final IconData icon;

  /// Which tint to use.
  final TileTone tone;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final (Color bg, Color fg) = switch (tone) {
      TileTone.emerald => (t.soft, t.pri),
      TileTone.gold => (t.goldSoft, t.goldText),
      TileTone.blue => (t.sicBlueBg, t.sicBlueFg),
      TileTone.rose => (t.sicRoseBg, t.sicRoseFg),
      TileTone.danger => (t.sicRoseBg, t.danger),
    };
    return Container(
      width: 42.w,
      height: 42.w,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(KhatwaRadii.button.r),
      ),
      child: Icon(icon, size: 21.w, color: fg),
    );
  }
}

/// The small trailing value pill (the design's `.set-value`).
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

/// The gold "جديد" badge on the updates row (the design's `.update-badge`).
class NewBadge extends StatelessWidget {
  /// Creates the badge.
  const NewBadge(this.label, {super.key});

  /// The badge text.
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

/// One setting row (the design's `.setrow`).
///
/// Pressing it shows the design's light fade — never a bordered rectangle.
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

  /// The Lucide glyph in the tile.
  final IconData icon;

  /// The row title.
  final String title;

  /// The optional second line.
  final String? subtitle;

  /// Called on tap; null makes the row inert.
  final VoidCallback? onTap;

  /// Called on long-press (used by the hidden update diagnostics).
  final VoidCallback? onLongPress;

  /// The tile tint.
  final TileTone tone;

  /// A custom trailing widget (e.g. a switch). Takes precedence over [value].
  final Widget? trailing;

  /// A trailing value pill.
  final String? value;

  /// Whether to show the RTL "forward" chevron.
  final bool showChevron;

  /// Whether this row destroys something.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final titleColor = danger ? t.danger : t.ink;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        splashColor: Colors.transparent,
        highlightColor: t.card2.withValues(alpha: 0.6),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: KhatwaSpace.rowX.w,
            vertical: KhatwaSpace.rowY.h,
          ),
          child: Row(
            children: <Widget>[
              IconTile(icon: icon, tone: danger ? TileTone.danger : tone),
              SizedBox(width: KhatwaSpace.row.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(title, style: KhatwaText.rowTitle(titleColor)),
                    if (subtitle != null) ...<Widget>[
                      SizedBox(height: 2.h),
                      Text(
                        subtitle!,
                        style: KhatwaText.rowSub(t.muted),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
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
                  Icon(Lu.chevronLeft, size: 17.w, color: t.muted),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
