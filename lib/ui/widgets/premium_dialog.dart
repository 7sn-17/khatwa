import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The one surface every premium modal is drawn on: the app's deep-green
/// «warm mushaf» ground with gold light on it (owner, 2026-12-13).
///
/// It is **deliberately theme-independent**: the ground is the hero emerald and
/// the ink on it is warm white, so the same modal is correct in light and dark
/// without a second palette (exactly like the invitation card and the wird
/// card). That is also why it takes no `KhatwaTokens`: a token-coloured modal
/// would change its whole identity at the brightness midpoint.
///
/// No `BackdropFilter` and no per-frame `Opacity` anywhere here — the softness
/// is a real drop shadow, not a blur of what is behind it.
abstract final class PremiumTones {
  /// The gold that reads on the deep ground (the card's own tone, not
  /// [KhatwaColors.gold], which is too dark to be legible on green).
  static const Color gold = Color(0xFFE7C26E);

  /// The ink the gold buttons carry.
  static const Color goldInk = Color(0xFF1B1405);

  /// The ink the gold buttons carry.
  static const Color goldInk = Color(0xFF1B1405);

  /// Body copy on the ground.
  static const Color body = Color(0xFFB9D8CE);

  /// A warm line that says "no" without shouting: a refusal sits on green.
  static const Color refusal = Color(0xFFFFB59E);

  /// The hairline that draws the medallion and the card's own edge.
  static const Color hairline = Color(0x33E7C26E);

  /// A translucent white pane: the code field, the tool tiles.
  static const Color pane = Color(0x1AFFFFFF);
}

/// A premium modal: the gold medallion, the title, the sentence that explains
/// it, then whatever the modal is for.
///
/// The body is a [KhatwaDialogBody] — capped at 85% of the screen and
/// scrollable — so a small phone, a large text scale or an open keyboard grows
/// the modal's scrolling instead of painting overflow stripes.
class KhatwaPremiumModal extends StatelessWidget {
  /// Creates a premium modal.
  const KhatwaPremiumModal({
    required this.icon,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
    super.key,
  });

  /// The glyph in the gold medallion.
  final IconData icon;

  /// The modal's own title, in white.
  final String title;

  /// One warm sentence under it, when the modal needs one.
  final String? subtitle;

  /// A control in the top-start corner (a close button, say).
  final Widget? trailing;

  /// Everything under the heading.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // The body is capped against the height that is really **left** — the
    // screen minus an open keyboard — so a small phone never has the gold
    // button hidden behind the keys.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = (MediaQuery.sizeOf(context).height - keyboard) * 0.88;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      constraints: const BoxConstraints(maxWidth: 400),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: PremiumTones.hairline),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x6605140F),
            blurRadius: 64,
            offset: Offset(0, 28),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: KhatwaDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (trailing != null) ...[trailing!, const SizedBox(height: 6)],
              Center(
                child: Container(
                  width: 58,
                  height: 58,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0x24E7C26E),
                    border: Border.fromBorderSide(
                      BorderSide(color: PremiumTones.hairline),
                    ),
                  ),
                  child: Icon(icon, size: 26, color: PremiumTones.gold),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.4,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.85,
                    color: PremiumTones.body,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens [builder] as a centred premium modal.
///
/// The page is wrapped in a transparency `Material` (without one every `Text`
/// inherits Flutter's yellow double-underlined error style) and the barrier is
/// a **plain dim**, never a blur — the dim lives on the route, so tapping away
/// still reaches it.
Future<T?> showKhatwaPremiumDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    // Dark mode dims harder: a light page under a heavy black scrim reads as a
    // black screen, and the same scrim over a dark one reads as nothing.
    barrierColor: isDark ? const Color(0xAA05140F) : const Color(0x6605140F),
    builder: (dialogContext) => Material(
      type: MaterialType.transparency,
      // The keyboard lifts the modal instead of covering its button.
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(dialogContext).bottom,
        ),
        child: Center(child: builder(dialogContext)),
      ),
    ),
  );
}

/// The circular close control the premium modals carry when they offer no other
/// way out: 40px, gold on the hairline, never a bare glyph.
class PremiumClose extends StatelessWidget {
  /// Creates the close control.
  const PremiumClose({required this.label, this.onPressed, super.key});

  /// What it does, for a screen reader (there is no visible text).
  final String label;

  /// Called instead of the default `pop`, when the caller has state to settle.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Semantics(
        button: true,
        label: label,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Material(
            color: PremiumTones.pane,
            shape: const CircleBorder(
              side: BorderSide(color: PremiumTones.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed ?? () => Navigator.of(context).maybePop(),
              child: const Icon(
                LucideIcons.x,
                size: 19,
                color: PremiumTones.body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
