import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/referral_stats.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/referral_provider.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// Copies the member's invitation code, and says so.
///
/// The code is never empty when this is called: the button that calls it is
/// disabled until the code has arrived (see [ReferralCard]), so there is no
/// path to copying nothing.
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

/// Opens the native share sheet with the invitation — the exact message, the
/// member's own code inside it.
Future<void> shareReferralInvite(BuildContext context, String code) => SharePlus
    .instance
    .share(ShareParams(text: AppConstants.referralShareAr(referralCode: code)));

/// The member's invitation, as a premium card: their code, who joined with it,
/// and the two things they can do with it.
///
/// One widget for the Profile hub and for the leaderboard's help sheet, so the
/// two can never disagree about the code, the count or the buttons.
class ReferralCard extends ConsumerWidget {
  /// Creates the card.
  const ReferralCard({this.inSheet = false, super.key});

  /// Inside the help sheet the card repeats nothing the sheet already said.
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // Watching the pending pump here is deliberate: this is a surface that can
    // afford the request, so a code entered while offline lands the moment the
    // member opens their invitation.
    ref.watch(pendingReferralProvider);
    final stats = ref.watch(referralStatsProvider);

    return _CardBody(
      l10n: l10n,
      stats: stats.value,
      loading: stats.isLoading && !stats.hasValue,
      failed: stats.hasError && !stats.hasValue,
      inSheet: inSheet,
      onRetry: () => ref.invalidate(referralStatsProvider),
      onCopy: (code) => unawaited(copyReferralCode(context, code)),
      onShare: (code) => unawaited(shareReferralInvite(context, code)),
    );
  }
}

class _CardBody extends StatelessWidget {
  const _CardBody({
    required this.l10n,
    required this.stats,
    required this.loading,
    required this.failed,
    required this.inSheet,
    required this.onRetry,
    required this.onCopy,
    required this.onShare,
  });

  final AppLocalizations l10n;
  final ReferralStats? stats;
  final bool loading;
  final bool failed;
  final bool inSheet;
  final VoidCallback onRetry;
  final ValueChanged<String> onCopy;
  final ValueChanged<String> onShare;

  @override
  Widget build(BuildContext context) {
    final code = stats?.code ?? '';
    final ready = !loading && !failed && code.isNotEmpty;
    final points = stats?.pointsEach ?? AppConstants.referralPointsEach;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment(-0.34, -1),
          end: Alignment(0.34, 1),
          colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(LucideIcons.gift, size: 20, color: Color(0xFFE7C26E)),
              const SizedBox(width: 8),
              Text(
                l10n.referralInviteFriends,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
          if (!inSheet) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              l10n.referralInviteSub(points),
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: Color(0xFFB9D8CE),
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          const SizedBox(height: 14),
          // The code itself: large, letter-spaced, in the app's gold — the one
          // thing this card exists to hand over.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: const Color(0x1AFFFFFF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x33E7C26E)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    ready ? code : '••••••',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontSize: ready ? 26 : 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 6,
                      color: ready
                          ? const Color(0xFFE7C26E)
                          : const Color(0x66E7C26E),
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                if (loading)
                  const KhatwaSpinner(color: Color(0xFFE7C26E), size: 18)
                else if (ready)
                  IconButton(
                    onPressed: () => onCopy(code),
                    icon: const Icon(LucideIcons.copy, size: 20),
                    color: const Color(0xFFE7C26E),
                    tooltip: l10n.referralCopyCode,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (failed)
            _Footnote(
              text: l10n.errorGeneric,
              action: l10n.retry,
              onAction: onRetry,
            )
          else ...<Widget>[
            Text(
              l10n.referralFriendsJoined('${stats?.joined ?? 0}'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              (stats?.hasInvitees ?? false)
                  ? (stats?.hasPendingInvitees ?? false
                        ? l10n.referralFriendsReading('${stats!.confirmed}')
                        : l10n.referralInviteSub(points))
                  : l10n.referralNoFriends,
              style: const TextStyle(
                fontSize: 12,
                height: 1.6,
                color: Color(0xFFB9D8CE),
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: _CardButton(
                  icon: LucideIcons.copy,
                  label: l10n.referralCopyCode,
                  onTap: ready ? () => onCopy(code) : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _CardButton(
                  icon: LucideIcons.share2,
                  label: l10n.referralShareInvite,
                  gold: true,
                  // Never a broken invitation: the button stays dead until the
                  // code is really there.
                  busy: loading,
                  onTap: ready ? () => onShare(code) : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One of the card's two actions: full width, minimum height, a spinner inside
/// while it waits (never a second tap).
class _CardButton extends StatelessWidget {
  const _CardButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.gold = false,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool gold;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final ink = gold ? const Color(0xFF1B1405) : Colors.white;
    final fill = gold ? const Color(0xFFE7C26E) : const Color(0x22FFFFFF);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: onTap == null ? fill.withValues(alpha: 0.55) : fill,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (busy)
              KhatwaSpinner(color: ink, size: 16)
            else
              Icon(icon, size: 17, color: ink),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: onTap == null && !gold ? const Color(0xB3FFFFFF) : ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote({
    required this.text,
    required this.action,
    required this.onAction,
  });

  final String text;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      Expanded(
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 12.5,
            color: Color(0xFFB9D8CE),
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
      TextButton(
        onPressed: onAction,
        child: Text(
          action,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: Color(0xFFE7C26E),
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
    ],
  );
}

/// The leaderboard's «؟»: what invitations are, what they pay, and the member's
/// own code — without leaving the board.
///
/// One sheet for the whole app; the Profile opens its own card instead,
/// which is the same [ReferralCard].
Future<void> showReferralHelpSheet(BuildContext context) =>
    showKhatwaSheet<void>(
      context,
      builder: (sheetContext) {
        final l10n = AppLocalizations.of(sheetContext);
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(LucideIcons.helpCircle, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.referralHelpTitle,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l10n.referralHelpBody(AppConstants.referralPointsEach),
                style: Theme.of(sheetContext).textTheme.bodyMedium
                    ?.copyWith(height: 1.8),
              ),
              const SizedBox(height: 16),
              const ReferralCard(inSheet: true),
            ],
          ),
        );
      },
    );
