import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/countdown_label.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/reports_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The kindly notice a suspended member sees where the actions live.
///
/// The server refuses every write while a suspension runs; this is how the app
/// says so — a title, one plain sentence that reading is still allowed, the
/// reason the admin recorded, and the remaining time counted from the
/// **server's** clock. It draws nothing at all for a member who is not
/// suspended, so a screen may place it unconditionally.
///
/// One small read (`my_sanction_state`) feeds it; nothing here polls.
class SuspensionNotice extends ConsumerWidget {
  /// Creates the notice.
  const SuspensionNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(mySanctionStateProvider).valueOrNull;
    if (state == null || !state.suspended) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final endsAt = state.endsAt;
    final left = endsAt == null
        ? null
        : sanctionCountdown(endsAt, state.clock, l10n);
    final reason = state.reason;
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: KhatwaCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Lu.shield, size: 18, color: t.muted),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    l10n.suspendedTitle,
                    style: KhatwaText.rowTitle(t.ink),
                  ),
                ),
                if (left != null) ValuePill(left),
              ],
            ),
            SizedBox(height: 6.h),
            Text(l10n.suspendedBody, style: KhatwaText.meta(t.muted)),
            if (reason != null && reason.isNotEmpty) ...<Widget>[
              SizedBox(height: 4.h),
              Text(
                l10n.suspendedReason(reason),
                style: KhatwaText.meta(t.muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The one sentence an action shows when the server refused it because the
/// account is suspended — with the remaining time when the state is known.
String suspensionMessage(
  AppLocalizations l10n, {
  DateTime? endsAt,
  DateTime? clock,
}) {
  if (endsAt == null || clock == null) return l10n.accountSuspended;
  return '${l10n.accountSuspended} '
      '${sanctionCountdown(endsAt, clock, l10n)}';
}
