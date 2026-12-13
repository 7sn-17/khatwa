import 'dart:async';

import 'package:flutter/services.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// The two things a member does with **their own** invitation, in one place:
/// copy the code, and send the ready message.
///
/// They are shared by the redeem modal's «كودك» view and by Settings'
/// «مشاركة التطبيق», so the message and the confirmation sentence cannot drift
/// between the two surfaces.

/// Copies the member's own code, and says so.
///
/// The code is never empty when this is called: every caller waits for it (the
/// modal reads it from `my_referral_stats`, Settings fetches it first), so
/// is no path to copying nothing.
Future<void> copyReferralCode(BuildContext context, String code) async {
  await Clipboard.setData(ClipboardData(text: code));
  if (!context.mounted) return;
  KhatwaToast.show(
    context,
    title: AppLocalizations.of(context).referralCodeCopied,
    detail: code,
    icon: LucideIcons.check,
  );
}

/// Opens the native share sheet with the invitation — the one message
/// ([AppConstants.referralShareAr]), the member's own code inside it.
Future<void> shareReferralInvite(BuildContext context, String code) => SharePlus
    .instance
    .share(ShareParams(text: AppConstants.referralShareAr(referralCode: code)));
