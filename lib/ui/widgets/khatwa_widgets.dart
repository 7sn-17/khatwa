import 'package:flutter_svg/flutter_svg.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/ui/models/group_look.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/design/khatwa_group_avatar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Shared building blocks for every Khatwa screen.
/// All strings come from the caller via AppLocalizations; no Arabic
/// is hardcoded in these widgets.

/// Press feedback: scales the child down while pressed, springing
/// back on release — the HTML prototype's `:active` scale on
/// buttons and icons, as native Flutter motion. Uses a [Listener]
/// so it never competes with the child's own tap handling.
class KhatwaPressScale extends StatefulWidget {
  const KhatwaPressScale({
    super.key,
    required this.child,
    this.pressedScale = 0.97,
  });

  final Widget child;

  /// Scale while pressed (HTML: .9 on the freeze button, .93 on
  /// nav buttons, .97 on the finish button).
  final double pressedScale;

  @override
  State<KhatwaPressScale> createState() => _KhatwaPressScaleState();
}

class _KhatwaPressScaleState extends State<KhatwaPressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) {
        if (mounted) setState(() => _pressed = true);
      },
      onPointerUp: (_) {
        if (mounted) setState(() => _pressed = false);
      },
      onPointerCancel: (_) {
        if (mounted) setState(() => _pressed = false);
      },
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// The body of a dialog or a busy card: never taller than the screen, always
/// scrollable.
///
/// A dialog that cannot fit its own text does not clip — it paints Flutter's
/// yellow-and-black **overflow stripes** at the bottom edge, which is exactly
/// the «two yellow lines under the text» the owner reported in the leave
/// window (owner, 2026-12-12), and it happens at a large text scale or on a
/// short screen even when it looks fine on the developer's phone. Capping the
/// body at [fraction] of the screen and scrolling inside that cap makes the
/// overflow impossible: nothing is clipped and nothing is hidden.
class KhatwaDialogBody extends StatelessWidget {
  /// Creates a capped, scrollable dialog body.
  const KhatwaDialogBody({
    required this.child,
    this.fraction = 0.85,
    super.key,
  });

  /// The dialog's content.
  final Widget child;

  /// The most of the screen's height the body may take (0–1).
  final double fraction;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * fraction,
      ),
      child: SingleChildScrollView(child: child),
    );
  }
}

/// The small spinner a control shows while it waits for the server.
///
/// One widget on purpose: every action that must wait for the server disables
/// its control and shows this in place of its icon (or pill label), so a press
/// can never be sent twice and the user is never left guessing whether the tap
/// registered. A success is the only thing that then animates; a refusal
/// re-enables the control and says one clean sentence.
class KhatwaSpinner extends StatelessWidget {
  const KhatwaSpinner({
    super.key,
    required this.color,
    this.size = 16,
    this.strokeWidth = 2,
  });

  /// The ring's colour (matches the ink it replaces).
  final Color color;

  /// The square the ring fills.
  final double size;

  /// Ring thickness.
  final double strokeWidth;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CircularProgressIndicator(
      strokeWidth: strokeWidth,
      color: color,
      strokeCap: StrokeCap.round,
    ),
  );
}

/// Gold primary button (e.g. "أنهيت وردي").
class KhatwaGoldButton extends StatelessWidget {
  const KhatwaGoldButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 52,
    this.busy = false,
    this.busyLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// The action is with the server: the button goes dead and a spinner takes
  /// the icon's place **inside** it. The button's height is fixed and its
  /// width is full, so its shape cannot change mid-tap.
  final bool busy;

  /// What the label becomes while [busy]. Defaults to [label].
  final String? busyLabel;

  /// HTML gold buttons are flat (elevation 0) with DARK text
  /// (#1B1405) on solid gold, radius 14 — the theme's
  /// ElevatedButton default (white text, radius 16) is wrong
  /// here, so the style is set explicitly.
  final double height;

  @override
  Widget build(BuildContext context) {
    // A **minimum**, not a fixed height: a long label (a busy label, a large
    // text scale) wraps and the button grows instead of overflowing — an
    // overflow paints Flutter's yellow stripes under the text, which is the
    // «two yellow lines» the owner saw under «جارٍ المغادرة…» (2026-12-12).
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: busy ? null : onPressed,
          // Flat like the HTML: the theme's ElevatedButton has the
          // default elevation 2, whose shadow bled onto the buttons
          // below. Elevation 0 + transparent shadow removes it.
          style: ElevatedButton.styleFrom(
            backgroundColor: KhatwaColors.gold,
            foregroundColor: const Color(0xFF1B1405),
            elevation: 0,
            shadowColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          icon: busy
              ? const KhatwaSpinner(size: 20, color: Color(0xFF1B1405))
              : (icon == null ? const SizedBox.shrink() : Icon(icon, size: 20)),
          label: Text(
            busy ? (busyLabel ?? label) : label,
            maxLines: 2,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

/// Secondary outline button (e.g. "اقرأ الآن").
class KhatwaOutlineButton extends StatelessWidget {
  const KhatwaOutlineButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    // Dark mode: the value is bright --pri (#4CC5A5) — dark
    // emerald (#0E5A4F) on a dark card is nearly invisible.
    final accent = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: icon == null
              ? const SizedBox.shrink()
              : Icon(icon, size: 20, color: accent),
          label: Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDark ? Colors.white : KhatwaColors.emerald,
              fontWeight: FontWeight.w700,
            ),
          ),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: accent, width: 1.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ),
    );
  }
}

/// A group's identity tile: the picture its admin uploaded when there is one,
/// its gradient + icon otherwise.
///
/// Every place a group is listed draws this ONE widget — the Today card, the
/// group chooser sheet, the discovery list — so an uploaded picture appears in
/// all of them at once, and a group that has none keeps exactly the tile it
/// had before.
class GroupTile extends StatelessWidget {
  /// Creates a group tile.
  const GroupTile({
    required this.color,
    required this.colorEnd,
    required this.iconName,
    super.key,
    this.pictureUrl,
    this.size = 34,
    this.radius = 11,
    this.iconSize = 23,
  });

  /// The tile's gradient stops, from the group's own colour family.
  final Color color;
  final Color colorEnd;

  /// The stored icon name (`GroupLook.iconFor` turns it into a glyph).
  final String iconName;

  /// The uploaded picture, when the read behind this tile carries one.
  final String? pictureUrl;

  /// Square side, in logical pixels — each call site keeps its own geometry.
  final double size;

  /// Corner radius.
  final double radius;

  /// Glyph size for the gradient fallback.
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    // Nothing is drawn here: the shared group tile is the only group square in
    // the app, so this class keeps its name and its call sites and delegates.
    return KhatwaGroupAvatar(
      colors: (color, colorEnd),
      icon: GroupLook.iconFor(iconName),
      pictureUrl: pictureUrl,
      size: size,
      radius: radius,
      iconSize: iconSize,
    );
  }
}

// The icon vocabulary and the palette live in `lib/ui/models/group_look.dart`,
// shared with both pickers: they used to be three copies, and the tile's copy
// understood 6 of the 24 icons the pickers offered.

/// Small stat block used on the Today card (streak / points / etc.).
class StatBlock extends StatelessWidget {
  const StatBlock({
    super.key,
    required this.value,
    required this.label,
    this.onTap,
  });

  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Dark mode: the value is bright --pri (#4CC5A5) — dark
    // emerald (#0E5A4F) on a dark card is nearly invisible.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final Widget child = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(color: accent),
        ),
        const SizedBox(height: 2),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
    if (onTap == null) {
      return child;
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: child,
      ),
    );
  }
}

/// Section title with an optional trailing action.
class SectionTitle extends StatelessWidget {
  const SectionTitle({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        if (actionLabel != null)
          TextButton(
            onPressed: onAction,
            child: Text(
              actionLabel!,
              style: TextStyle(
                color: Theme.of(context).brightness == Brightness.dark
                    ? KhatwaColors.emeraldDark
                    : KhatwaColors.emerald,
              ),
            ),
          ),
      ],
    );
  }
}

/// The app's one empty state: an illustration, a title, a sentence, and the
/// action that ends the emptiness.
///
/// Every list that can be empty uses this — a bare line of small text is what
/// the screens used to show, and it reads like a failure instead of a fresh
/// start. The art is monoline SVG tinted to the theme's own emerald
/// ([KhatwaColors.emerald] / [KhatwaColors.emeraldDark]), so one file is
/// correct in light and dark and **no** second dark-mode asset is needed.
///
/// [icon] is still supported for the handful of places that have no drawing
/// (the ranking's "no data yet"): same layout, a glyph in the same soft disc.
class KhatwaEmptyState extends StatelessWidget {
  const KhatwaEmptyState({
    super.key,
    required this.title,
    required this.detail,
    this.icon,
    this.illustration,
    this.glyph,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  }) : assert(
         icon != null || illustration != null || glyph != null,
         'an empty state needs a drawing or a glyph',
       );

  /// A glyph, when there is no illustration.
  final IconData? icon;

  /// A ready-made mark for a feature whose approved icon is not in the fonts
  /// (the suggestions board passes the Megaphone 02). Wins over [icon].
  final Widget? glyph;

  /// An asset under `assets/illustrations/` (drawn with `flutter_svg`).
  final String? illustration;

  final String title;
  final String detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Tighter vertical rhythm, for an empty state inside a card or a sheet.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    // Dark mode: bright --pri tile + icon — the dark-emerald tile
    // (#0E5A4F at 12%) and icon were nearly invisible on dark.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final art = compact ? 104.0 : 132.0;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 24,
        vertical: compact ? 18 : 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (illustration != null)
            // The art is tinted, not recoloured by a second asset: `srcIn`
            // keeps every internal opacity of the drawing and takes the theme's
            // emerald for the ink.
            SvgPicture.asset(
              illustration!,
              width: art,
              height: art,
              colorFilter: ColorFilter.mode(accent, BlendMode.srcIn),
              excludeFromSemantics: true,
            )
          else
            CircleAvatar(
              radius: compact ? 30 : 36,
              backgroundColor: accent.withValues(alpha: isDark ? 0.16 : 0.12),
              child:
                  glyph ?? Icon(icon, size: compact ? 26 : 32, color: accent),
            ),
          SizedBox(height: compact ? 12 : 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: compact ? 15 : 17,
              fontWeight: FontWeight.w700,
              height: 1.4,
              color: isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: compact ? 12.5 : 13.5,
              height: 1.85,
              color: isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          if (actionLabel != null) ...<Widget>[
            SizedBox(height: compact ? 14 : 18),
            KhatwaGoldButton(label: actionLabel!, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}

/// A one-line settings row: small 34px icon, title, value beside it.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.value,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    // Dark mode: bright --pri icon — dark emerald on a dark card
    // is nearly invisible.
    final accent = Theme.of(context).brightness == Brightness.dark
        ? KhatwaColors.emeraldDark
        : KhatwaColors.emerald;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(icon, size: 20, color: accent),
      title: Text(title, style: Theme.of(context).textTheme.bodyMedium),
      trailing:
          trailing ??
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (value != null)
                Text(value!, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(width: 4),
              const Icon(LucideIcons.chevronLeft, size: 18),
            ],
          ),
    );
  }
}

/// The bid badge (HTML `.bid-badge`): a gold pill, LTR, with a
/// gavel icon, "+N" and a check when the bid was finished; a
/// dashed gold outline with a clock when it is still pending.
/// Pops in with the HTML `badgePop` spring. Shared by the
/// general ranking and the group ranking.
///
/// Sized to read at a glance next to a 14.5–16px name — MUCH
/// bigger than the HTML 10.5–11.5px badge, which rendered almost
/// invisible in the members and ranking rows: 18px text / 20px
/// icon (small) and 19px text / 21px icon (large), with generous
/// padding and a 2px border so the gold (finished) and dashed
/// (pending) badges are obvious at a glance. The large size is
/// capped at 19px so a long name ("أحمد الخطيب") still fits
/// beside it in the members row without truncating.
/// The bid badge: a gold pill "+N ✓" when the bid was finished, a
/// dashed gold outline "+N" with a pulsing clock when it was not.
///
/// `tight: true` is for the name lines in the Members and Ranking
/// tabs: the badge must sit ON the name line exactly like the small
/// "مشرف" chip does (HTML `.mname`: name + rolechip + bidBadge in
/// one inline span) — directly after the name, and after the
/// "مشرف" chip when the member is an admin. A full-height badge
/// (55px) in the name row stretches the row to 55px, so the status
/// line below the name sits a whole empty line down (measured
/// 21.5px for a pending bidder vs 2.0px without a bid) and the
/// badge looks detached from the name. In tight mode the badge
/// keeps its painted size (only a little less vertical padding)
/// but its LAYOUT height is the name line: an Align with
/// heightFactor 0.44 centres it on the name line without pushing
/// the status line down. The overflow is ~12px each side, inside
/// the row/card padding (13px row padding in Members, 14/18px
/// card padding in Ranking), so nothing is cut off.
class KhatwaBidBadge extends StatelessWidget {
  const KhatwaBidBadge({
    super.key,
    required this.entry,
    this.small = true,
    this.tight = false,
    this.compact = false,
    this.moderate = false,
  });

  final UiRankingEntry entry;
  final bool small;

  /// Name-line mode (Members + Ranking tabs): layout height is the
  /// name line, the badge paints centred on it. See the class doc.
  final bool tight;

  /// Moderate size for the GROUP RANKING tab only (2026-12-09):
  /// the tight badge had grown to 21/22px text with 23/24px icons
  /// — bigger than the 16px ranking name, dominating the row.
  /// Moderate is 13px text / 15px icons, ~23px painted height,
  /// balanced with the name, still directly after it with no gap.
  /// (Reduced 2026-12-09: was 14px / 16px — the user said the
  /// badge was a little too big; this is a small reduction only.)
  final bool moderate;

  /// ORIGINAL size, restored exactly: the HTML `.bid-badge`
  /// (font 11.5px, 10.5px in rank rows / podium, 13px icons,
  /// padding 4px 9px done / 2.5px 8px pending, 1.5px dashed
  /// border, 4px gaps). Used by the GENERAL ranking screen only,
  /// which was enlarged far beyond this by mistake. Group
  /// Members/Ranking keep their (deliberately bigger) badge.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final member = entry.member;
    final bid = member.bidPages ?? 0;
    if (bid <= 0) return const SizedBox.shrink();
    final done = member.bidFinished;
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final iconSize = compact ? 13.0 : (moderate ? 15.0 : (small ? 23.0 : 24.0));
    final textSize = compact ? 10.5 : (moderate ? 13.0 : (small ? 21.0 : 22.0));
    final Widget badge = Container(
      padding: EdgeInsets.symmetric(
        // Tight mode: less horizontal padding so the bigger
        // member name (15px) still fits beside the badge, and
        // less vertical padding so the painted badge is ~44px
        // and its overflow stays inside the row/card padding.
        // Compact = the ORIGINAL HTML badge: 4px 9px done,
        // 2.5px 8px pending. Moderate = Group Ranking only:
        // 3.5px vertical padding, ~23px painted height.
        horizontal: compact
            ? (done ? 9 : 8)
            : (moderate ? 7 : (tight ? 10 : 13)),
        vertical: compact
            ? (done ? 4 : 2.5)
            : (moderate ? 3.5 : (tight ? 7 : (small ? 11 : 12))),
      ),
      decoration: BoxDecoration(
        gradient: done
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xFFE7C26E), KhatwaColors.gold],
              )
            : null,
        color: done ? null : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: done
            ? null
            : Border.all(
                color: KhatwaColors.gold,
                width: compact ? 1.5 : (moderate ? 1.5 : 2),
              ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (done)
            Icon(
              LucideIcons.gavel,
              size: iconSize,
              color: const Color(0xFF3D2C05),
            )
          else
            _ClockPulse(
              size: iconSize,
              color: isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText,
            ),
          SizedBox(width: compact ? 4 : (moderate ? 4 : 6)),
          Text(
            '+$bid',
            style: TextStyle(
              fontSize: textSize,
              fontWeight: FontWeight.w800,
              color: done
                  ? const Color(0xFF3D2C05)
                  : (isDark
                        ? KhatwaColors.goldTextDark
                        : KhatwaColors.goldText),
              fontFamily: AppTheme.fontFamily,
            ),
          ),
          if (done) ...<Widget>[
            SizedBox(width: compact ? 4 : (moderate ? 4 : 6)),
            Icon(
              LucideIcons.check,
              size: iconSize,
              color: const Color(0xFF3D2C05),
            ),
          ],
        ],
      ),
    );
    // The badge reads left-to-right, like the HTML
    // (`direction:ltr`), even in the RTL layout.
    final Widget ltrBadge = Directionality(
      textDirection: TextDirection.ltr,
      child: badge,
    );
    if (tight) {
      // Name-line mode: the layout height is the ~21px name line
      // and the badge paints centred on it (see the class doc).
      // NO pop animation here: the TweenAnimationBuilder restarts
      // on every parent rebuild, so screenshots (and the user)
      // kept catching the badge mid-pop at ~0.58 scale — small
      // and detached from the name, in a void. In tight mode the
      // badge must always paint at full size, touching the name.
      // Align with factors sizes itself to the badge (widthFactor
      // 1.0) times heightFactor, and — unlike UnconstrainedBox —
      // does NOT report the intentional overflow as an error, so
      // the golden tests stay green and no stripes are painted.
      // heightFactor 0.44 of the ~46–50px badge gives a ~20–22px
      // layout height, i.e. the name line. Moderate badges paint
      // only ~25px tall, so they need heightFactor 0.8 for the
      // same ~20px layout height.
      return Align(
        widthFactor: 1,
        heightFactor: moderate ? 0.8 : 0.44,
        child: ltrBadge,
      );
    }
    // Pop animation only outside name lines (bidders list,
    // member sheet): scale 0.5 -> 1 with overshoot.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.5, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: const Cubic(0.34, 1.56, 0.64, 1),
      builder: (context, scale, child) {
        return Transform.scale(scale: scale, child: child);
      },
      child: ltrBadge,
    );
  }
}

/// The pending bid badge's clock — HTML `clockPulse` (1.8s,
/// looping): scales 1 → 1.25 and rotates to −8°, then back.
class _ClockPulse extends StatefulWidget {
  const _ClockPulse({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  State<_ClockPulse> createState() => _ClockPulseState();
}

class _ClockPulseState extends State<_ClockPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_controller.value);
        return Transform.rotate(
          angle: -8 * t * 3.14159 / 180,
          child: Transform.scale(scale: 1 + 0.25 * t, child: child),
        );
      },
      child: Icon(LucideIcons.clock, size: widget.size, color: widget.color),
    );
  }
}
