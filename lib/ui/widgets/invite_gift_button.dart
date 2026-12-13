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
    final gold = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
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
          width: 44,
          height: 44,
          child: Material(
            color: isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft,
            shape: CircleBorder(
              side: BorderSide(
                color: isDark
                    ? KhatwaColors.goldTextDark.withValues(alpha: 0.28)
                    : KhatwaColors.gold.withValues(alpha: 0.38),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey<String>('inviteGift'),
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: Icon(
                redeemed ? LucideIcons.check : LucideIcons.gift,
                size: 21,
                color: gold,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
