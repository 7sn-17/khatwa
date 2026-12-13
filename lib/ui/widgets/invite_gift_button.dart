import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Settings header's invitation action: a gold gift, or a checkmark once a
/// code has been redeemed (owner, 2026-12-13).
///
/// The state is the **server's** (`has_redeemed_invite`), so it survives a
/// reinstall, a second device and a cleared cache — a local flag would hand the
/// member a field the server is going to refuse.
class InviteGiftButton extends StatelessWidget {
  /// Creates the button.
  const InviteGiftButton({
    required this.redeemed,
    required this.onTap,
    super.key,
  });

  /// Whether an invitation code has already been redeemed.
  final bool redeemed;

  /// Opens the redeem modal — or, when [redeemed], says it is already done.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Deliberately quiet (owner, 2026-12-13): a gold-filled chip in the header
    // competed with the screen's own title, so the invitation is drawn exactly
    // like the other header control beside it — a card-coloured circle with a
    // hairline — and only the glyph carries the gold.
    return Semantics(
      button: true,
      label: redeemed
          ? l10n.referralAlreadyRedeemed
          : l10n.referralInviteFriends,
      child: Tooltip(
        message: redeemed
            ? l10n.referralAlreadyRedeemed
            : l10n.referralInviteFriends,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Material(
            color: isDark ? KhatwaColors.darkCard : Colors.white,
            shape: CircleBorder(
              side: BorderSide(
                color: isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey<String>('inviteGift'),
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: Icon(
                redeemed ? LucideIcons.check : LucideIcons.gift,
                size: 20,
                // Redeemed is a plain confirmation, so it drops the gold: the
                // one thing the gold still means is "there is something here".
                color: redeemed
                    ? (isDark
                          ? KhatwaColors.darkMuted
                          : KhatwaColors.lightMuted)
                    : (isDark
                          ? KhatwaColors.goldTextDark
                          : KhatwaColors.goldText),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
