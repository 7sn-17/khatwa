import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/permission_prompt_provider.dart';
import 'package:khatwa/ui/widgets/redeem_invite_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Asks the member for an invitation code — **once, at the start of the first
/// session**, after the two permission prompts (owner, 2026-12-13).
///
/// The order is the point: a member signs in, says yes or no to notifications,
/// and only then is asked about a code. «تخطي» ends it for good — a member who
/// said no is never asked again, and a member who was invited can still enter
/// one from their Profile.
///
/// The question is the **same modal** Settings opens from its gift
/// (owner, 2026-12-13), with this first-run copy in place of the settings copy:
/// one field, one set of refusals, one success state, one server call.
Future<void> presentReferralPrompt(BuildContext context, WidgetRef ref) async {
  final store = ref.read(permissionPromptStoreProvider);
  if (store.referralShown()) return;
  await store.setReferralShown(true);
  if (!context.mounted) return;

  final l10n = AppLocalizations.of(context);
  await showRedeemInviteDialog(
    context,
    title: l10n.referralPromptTitle,
    subtitle: l10n.referralPromptBody(AppConstants.referralPointsEach),
    skipLabel: l10n.referralPromptSkip,
    // A first-run question is answered, not dismissed: the system back button
    // must not leave it open-ended (the skip button is the way out).
    allowBack: false,
    barrierDismissible: false,
    showOwnCode: false,
  );
}
