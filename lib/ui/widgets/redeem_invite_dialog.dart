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
import 'package:khatwa/ui/widgets/referral_share.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the invitation modal. Answers whether the caller ended up linked to a
/// friend.
///
/// It is the **one** invitation surface: Settings' gift and the first-run
/// question both open this widget, and it has three faces —
///
/// * **enter** a friend's code (the default);
/// * **your own code**, one tap away from the link under the field, with the
///   ready message to share and a copy shortcut;
/// * the **celebration** once a code has been accepted.
///
/// so the field, the refusals, the success state, the member's own code and the
/// server call can never differ between surfaces.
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
  final linked = await showKhatwaDialog<bool>(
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

/// Which face of the invitation modal is showing.
enum _Stage { enter, mine, done }

/// The invitation modal itself.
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

  _Stage _stage = _Stage.enter;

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
    if (_busy || _stage == _Stage.done) return;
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
          _stage = _Stage.done;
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
    final stats = ref.watch(referralStatsProvider);
    final code = stats.value?.code ?? '';

    final (icon, title, subtitle) = switch (_stage) {
      _Stage.done => (
        LucideIcons.badgeCheck,
        l10n.referralSuccessTitle,
        l10n.referralSuccessBody(_points),
      ),
      _Stage.mine => (
        LucideIcons.gift,
        l10n.referralInviteFriends,
        l10n.referralHelpBody(AppConstants.referralPointsEach),
      ),
      _Stage.enter => (
        LucideIcons.gift,
        widget.title ?? l10n.referralInviteFriends,
        widget.subtitle ??
            l10n.redeemInviteBody(AppConstants.referralPointsEach),
      ),
    };

    return PopScope(
      canPop: widget.allowBack && !_busy,
      child: KhatwaPremiumModal(
        icon: icon,
        title: title,
        subtitle: subtitle,
        // A window with one exit is not a window: the close control appears
        // whenever the stage has no other way back.
        trailing: _stage == _Stage.enter && widget.skipLabel != null
            ? null
            : PremiumClose(label: l10n.close),
        child: switch (_stage) {
          _Stage.done => _success(l10n),
          _Stage.mine => _mine(l10n, stats: stats, code: code),
          _Stage.enter => _form(l10n),
        },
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

  /// The member's **own** code: big, copyable, and the ready message to send.
  Widget _mine(
    AppLocalizations l10n, {
    required AsyncValue<Object?> stats,
    required String code,
  }) {
    final ready = code.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // The code itself: the one thing this face exists to hand over, so it
        // is the biggest thing on it — and tapping copies, because that is
        // what a member does with a code.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: ready ? () => copyReferralCode(context, code) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            decoration: BoxDecoration(
              color: PremiumTones.pane,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: PremiumTones.hairline),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    ready ? code : '••••',
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 10,
                      color: ready
                          ? PremiumTones.gold
                          : PremiumTones.gold.withValues(alpha: 0.45),
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                if (stats.isLoading && !ready)
                  const KhatwaSpinner(color: PremiumTones.gold, size: 18)
                else if (ready)
                  const Icon(
                    LucideIcons.copy,
                    size: 19,
                    color: PremiumTones.gold,
                  ),
              ],
            ),
          ),
        ),
        if (stats.hasError && !ready) ...<Widget>[
          const SizedBox(height: 10),
          _Notice(
            text: l10n.errorGeneric,
            action: l10n.retry,
            onAction: () => ref.invalidate(referralStatsProvider),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Expanded(
              child: _SecondaryButton(
                icon: LucideIcons.copy,
                label: l10n.referralCopyCode,
                onTap: ready ? () => copyReferralCode(context, code) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: KhatwaGoldButton(
                label: l10n.referralShareInvite,
                icon: LucideIcons.share2,
                onPressed: ready
                    ? () => shareReferralInvite(context, code)
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        _Link(
          label: l10n.redeemInviteEnterCode,
          onTap: () => setState(() => _stage = _Stage.enter),
        ),
      ],
    );
  }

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
            fontSize: 24,
            fontWeight: FontWeight.w900,
            letterSpacing: 10,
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
        // «No code to enter?» — the way to the member's own code, right under
        // the field they are looking at (owner, 2026-12-13).
        _Link(
          label: l10n.redeemInviteShowMine,
          onTap: _busy ? null : () => setState(() => _stage = _Stage.mine),
        ),
        const SizedBox(height: 4),
        KhatwaGoldButton(
          key: const ValueKey<String>('redeemInviteAction'),
          label: l10n.redeemInviteAction,
          icon: LucideIcons.sparkles,
          busy: _busy,
          busyLabel: l10n.redeemInviteBusy,
          onPressed: _submit,
        ),
        if (widget.skipLabel != null) ...<Widget>[
          const SizedBox(height: 2),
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

/// A quiet text action on the modal's ground — the two ways between its faces.
class _Link extends StatelessWidget {
  const _Link({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      // A minimum, never a fixed height: a wrapped label grows the control.
      minimumSize: const Size.fromHeight(34),
      padding: const EdgeInsets.symmetric(vertical: 6),
    ),
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: PremiumTones.gold,
        fontFamily: AppTheme.fontFamily,
      ),
    ),
  );
}

/// The modal's second button: translucent, so the gold one stays the action.
class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 52),
    child: Material(
      color: onTap == null
          ? PremiumTones.pane.withValues(alpha: 0.5)
          : PremiumTones.pane,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 18, color: Colors.white),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// One refusal that is not the member's fault, with the way to try again.
class _Notice extends StatelessWidget {
  const _Notice({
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
            color: PremiumTones.body,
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
            color: PremiumTones.gold,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
    ],
  );
}
