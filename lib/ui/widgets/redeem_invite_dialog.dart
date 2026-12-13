import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/referral_provider.dart';
import 'package:khatwa/ui/widgets/code_input.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/premium_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the «Redeem an invitation code» modal. Answers whether the caller
/// ended up linked to a friend.
///
/// It is the **one** redeem surface: Settings' gift and the first-run question
/// both open this widget, so the field, the refusals, the success state and the
/// server call can never differ between them.
///
/// [skipLabel] draws a second way out under the button (the first-run question
/// offers «تخطي»); without it the modal carries a close control instead, so it
/// is never a window with one exit.
Future<bool> showRedeemInviteDialog(
  BuildContext context, {
  String? title,
  String? subtitle,
  String? skipLabel,
  bool allowBack = true,
  bool barrierDismissible = true,
}) async {
  final linked = await showKhatwaPremiumDialog<bool>(
    context,
    barrierDismissible: barrierDismissible,
    builder: (_) => RedeemInviteDialog(
      title: title,
      subtitle: subtitle,
      skipLabel: skipLabel,
      allowBack: allowBack,
    ),
  );
  return linked ?? false;
}

/// The redeem modal itself.
class RedeemInviteDialog extends ConsumerStatefulWidget {
  /// Creates the modal. Prefer [showRedeemInviteDialog].
  const RedeemInviteDialog({
    this.title,
    this.subtitle,
    this.skipLabel,
    this.allowBack = true,
    super.key,
  });

  /// The heading, when the caller has its own (the first-run question does).
  final String? title;

  /// The sentence under it, likewise.
  final String? subtitle;

  /// A second way out, drawn under the gold button.
  final String? skipLabel;

  /// Whether the system back gesture may close the modal.
  final bool allowBack;

  @override
  ConsumerState<RedeemInviteDialog> createState() => _RedeemInviteDialogState();
}

class _RedeemInviteDialogState extends ConsumerState<RedeemInviteDialog> {
  final TextEditingController _code = TextEditingController();

  /// One request at a time, ever: a second tap while this is true does nothing
  /// at all. The server is idempotent for its own part (the `referrals` key is
  /// the invitee), and this is the half that keeps the member from being told
  /// «جارٍ التفعيل…» twice.
  bool _busy = false;

  /// The modal's own view is the celebration once this is set.
  bool _linked = false;

  /// What the invitation paid, from the server's answer.
  int _points = AppConstants.referralPointsEach;

  /// One clean sentence for a refusal, in the member's own words.
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  String _sentence(AppLocalizations l10n, ReferralEntryStatus status) =>
      switch (status) {
        ReferralEntryStatus.invalid => l10n.referralErrorInvalid,
        ReferralEntryStatus.ownCode => l10n.referralErrorOwn,
        ReferralEntryStatus.alreadyReferred => l10n.referralErrorAlready,
        _ => l10n.referralErrorGeneric,
      };

  Future<void> _submit() async {
    if (_busy || _linked) return;
    final l10n = AppLocalizations.of(context);
    final code = _code.text.trim();
    if (code.length != AppConstants.referralCodeLength) {
      setState(() => _error = l10n.referralErrorInvalid);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    final result = await ref.read(referralEntryProvider.notifier).enter(code);
    if (!mounted) return;
    switch (result.status) {
      case ReferralEntryStatus.linked:
        // The celebration happens **here**, in the same surface the member is
        // looking at: the gift becomes a check and the points are named.
        setState(() {
          _busy = false;
          _linked = true;
          _points = result.points > 0 ? result.points : _points;
        });
      case ReferralEntryStatus.queued:
        // Nothing is lost: a code that cannot be sent is kept on the device and
        // lands by itself. Refusing it because the connection dropped would
        // throw away what the member typed — the worst possible answer.
        KhatwaToast.show(
          context,
          title: l10n.referralQueuedTitle,
          detail: l10n.referralQueuedBody,
          icon: LucideIcons.wifiOff,
        );
        Navigator.of(context).pop(false);
      case ReferralEntryStatus.invalid:
      case ReferralEntryStatus.ownCode:
      case ReferralEntryStatus.alreadyReferred:
      case ReferralEntryStatus.failed:
        // The field keeps what the member typed, so a typo is one edit away.
        setState(() {
          _busy = false;
          _error = _sentence(l10n, result.status);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      canPop: widget.allowBack && !_busy,
      child: KhatwaPremiumModal(
        icon: _linked ? LucideIcons.badgeCheck : LucideIcons.gift,
        title: _linked
            ? l10n.referralSuccessTitle
            : (widget.title ?? l10n.referralInviteFriends),
        subtitle: _linked
            ? l10n.referralSuccessBody(_points)
            : (widget.subtitle ??
                  l10n.redeemInviteBody(AppConstants.referralPointsEach)),
        trailing: _linked || widget.skipLabel != null
            ? null
            : PremiumClose(label: l10n.close),
        child: _linked ? _success(l10n) : _form(l10n),
      ),
    );
  }

  /// The gold «تم» that closes a successful redemption.
  Widget _success(AppLocalizations l10n) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      KhatwaGoldButton(
        label: l10n.done,
        icon: LucideIcons.check,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );

  Widget _form(AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: const ValueKey<String>('redeemInviteField'),
          controller: _code,
          autofocus: true,
          enabled: !_busy,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          keyboardType: TextInputType.text,
          // What the member types is what the server compares: uppercase, and
          // letters and digits only, from the first keystroke.
          inputFormatters: <TextInputFormatter>[
            CodeTextInputFormatter(length: AppConstants.referralCodeLength),
          ],
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
          maxLength: AppConstants.referralCodeLength,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          cursorColor: PremiumTones.gold,
          style: const TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w900,
            letterSpacing: 6,
            color: Colors.white,
            fontFamily: AppTheme.fontFamily,
          ),
          decoration: InputDecoration(
            hintText: l10n.referralCodeFieldHint,
            hintStyle: const TextStyle(
              fontSize: 12.5,
              letterSpacing: 0,
              fontWeight: FontWeight.w500,
              color: PremiumTones.body,
              fontFamily: AppTheme.fontFamily,
            ),
            counterText: '',
            filled: true,
            fillColor: PremiumTones.pane,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 16,
            ),
            border: _border(PremiumTones.hairline),
            enabledBorder: _border(PremiumTones.hairline),
            disabledBorder: _border(PremiumTones.hairline),
            focusedBorder: _border(PremiumTones.gold, width: 1.6),
          ),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Icon(
                LucideIcons.circleAlert,
                size: 15,
                color: PremiumTones.refusal,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.65,
                    color: PremiumTones.refusal,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        KhatwaGoldButton(
          key: const ValueKey<String>('redeemInviteAction'),
          label: l10n.redeemInviteAction,
          icon: LucideIcons.sparkles,
          busy: _busy,
          busyLabel: l10n.redeemInviteBusy,
          onPressed: _submit,
        ),
        if (widget.skipLabel != null) ...<Widget>[
          const SizedBox(height: 4),
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: SizedBox(
              width: double.infinity,
              child: Text(
                widget.skipLabel!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: PremiumTones.body,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  OutlineInputBorder _border(Color color, {double width = 1.2}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: BorderSide(color: color, width: width),
      );
}
