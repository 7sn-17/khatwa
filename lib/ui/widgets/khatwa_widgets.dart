import 'package:khatwa/core/media/image_urls.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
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
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// HTML gold buttons are flat (elevation 0) with DARK text
  /// (#1B1405) on solid gold, radius 14 — the theme's
  /// ElevatedButton default (white text, radius 16) is wrong
  /// here, so the style is set explicitly.
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onPressed,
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
        icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 20),
        label: Text(label),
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
    return SizedBox(
      height: 52,
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: icon == null
            ? const SizedBox.shrink()
            : Icon(icon, size: 20, color: accent),
        label: Text(
          label,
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

  /// The stored icon name (`groupIconFor` turns it into a glyph).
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The same ImageKit cover transform the rest of the app uses, so the photo
    // is fetched once, cached on disk for a year and drawn at this size.
    final photo = ImageUrls.cover(pictureUrl);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: photo == null
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[color, colorEnd],
              )
            : null,
        // The photo sits on the card's own soft tone while it loads, never on
        // nothing: a tile can never flash a dark square.
        color: photo == null
            ? null
            : (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: photo == null
          ? Icon(groupIconFor(iconName), size: iconSize, color: Colors.white)
          : KhatwaImage(
              url: photo,
              fit: BoxFit.cover,
              memCacheWidth: (size * 3).round(),
              placeholder: const SizedBox.shrink(),
              errorWidget: const SizedBox.shrink(),
            ),
    );
  }
}

/// The Lucide glyph for a group's stored icon name (`groups.icon_name`).
///
/// An unknown name falls back to the members glyph rather than to nothing, so
/// a card always has a picture.
IconData groupIconFor(String name) {
  switch (name) {
    case 'sunrise':
      return LucideIcons.sunrise;
    case 'moon':
      return LucideIcons.moon;
    case 'heart':
      return LucideIcons.heart;
    case 'book':
      return LucideIcons.bookOpen;
    case 'house':
      return LucideIcons.house;
    case 'users-round':
      return LucideIcons.usersRound;
    default:
      return LucideIcons.users;
  }
}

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

/// Calm empty state (e.g. a user in no group yet).
class KhatwaEmptyState extends StatelessWidget {
  const KhatwaEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    // Dark mode: bright --pri tile + icon — the dark-emerald tile
    // (#0E5A4F at 12%) and icon were nearly invisible on dark.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          CircleAvatar(
            radius: 36,
            backgroundColor: accent.withValues(alpha: isDark ? 0.16 : 0.12),
            child: Icon(icon, size: 32, color: accent),
          ),
          const SizedBox(height: 16),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (actionLabel != null) ...<Widget>[
            const SizedBox(height: 16),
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
