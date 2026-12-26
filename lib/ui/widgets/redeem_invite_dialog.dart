import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/referral_provider.dart';
import 'package:khatwa/ui/widgets/code_input.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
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
/// It is drawn on the app's **own** dialog surface — the same card, radius,
/// shadow, ink and muted tones as every other window, so it follows day and
/// night like the rest of the app and does not become a green island in a
/// light-mode screen (owner, 2026-12-13). The emerald is the emphasis, not the
/// ground.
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
  bool showOwnCode = true,
}) async {
  final linked = await showKhatwaDialog<bool>(
    context,
    barrierLabel: AppLocalizations.of(context).close,
    barrierDismissible: barrierDismissible,
    builder: (_) => RedeemInviteDialog(
      title: title,
      subtitle: subtitle,
      skipLabel: skipLabel,
      allowBack: allowBack,
      showOwnCode: showOwnCode,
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
    this.showOwnCode = true,
    super.key,
  });

  /// The heading, when the caller has its own (the first-run question does).
  final String? title;

  /// The sentence under it, likewise.
  final String? subtitle;

  /// A second way out, drawn under the primary button.
  final String? skipLabel;

  /// Whether the system back gesture may close the modal.
  final bool allowBack;

  /// Whether the enter-code face offers «ليس معك كود؟ اعرض كودك وشاركه».
  /// The first-run prompt turns this off: a new member is only being asked
  /// whether a friend gave them a code, not shown their own code before they
  /// have had a chance to enter Settings.
  final bool showOwnCode;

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

    // A request that never answers must not trap the member: the first-run
    // modal has no escape while it is busy. One honest sentence, and the field
    // keeps what was typed (owner's report, 2026-12-15).
    late final ReferralEntryResult result;
    try {
      result = await ref
          .read(referralEntryProvider.notifier)
          .enter(code)
          .timeout(const Duration(seconds: 15));
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.referralErrorGeneric;
      });
      return;
    }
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
      child: KhatwaDialogCard(
        // A window with one exit is not a window: the close control appears
        // whenever the stage has no other way back.
        onClose: _stage == _Stage.enter && widget.skipLabel != null
            ? null
            : () => Navigator.of(context).pop(false),
        closeLabel: l10n.close,
        icon: icon,
        title: title,
        subtitle: subtitle,
        child: switch (_stage) {
          _Stage.done => _success(l10n),
          _Stage.mine => _mine(l10n, stats: stats, code: code),
          _Stage.enter => _form(l10n),
        },
      ),
    );
  }

  /// The primary «تم» that closes a successful redemption.
  Widget _success(AppLocalizations l10n) => KhatwaButton(
    label: l10n.done,
    icon: LucideIcons.check,
    expand: true,
    onPressed: () => Navigator.of(context).pop(true),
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
        _CodePane(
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
                        ? _ink(context)
                        : _ink(context).withValues(alpha: 0.35),
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              if (stats.isLoading && !ready)
                KhatwaSpinner(color: _accent(context), size: 18)
              else if (ready)
                Icon(LucideIcons.copy, size: 19, color: _accent(context)),
            ],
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
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: KhatwaButton(
                label: l10n.referralCopyCode,
                icon: LucideIcons.copy,
                kind: KhatwaButtonKind.soft,
                expand: true,
                onPressed: ready ? () => copyReferralCode(context, code) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: KhatwaButton(
                label: l10n.referralShareInvite,
                icon: LucideIcons.share2,
                expand: true,
                onPressed: ready
                    ? () => shareReferralInvite(context, code)
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        _Link(
          label: l10n.redeemInviteEnterCode,
          onTap: () => setState(() => _stage = _Stage.enter),
        ),
      ],
    );
  }

  Widget _form(AppLocalizations l10n) {
    final line = _line(context);
    final accent = _accent(context);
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
          cursorColor: accent,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            letterSpacing: 10,
            color: _ink(context),
            fontFamily: AppTheme.fontFamily,
          ),
          decoration: InputDecoration(
            hintText: l10n.referralCodeFieldHint,
            hintStyle: TextStyle(
              fontSize: 13,
              letterSpacing: 0,
              fontWeight: FontWeight.w500,
              // Readable on the soft pane in both modes: the muted tone was a
              // shade too close to it in dark (owner's report, 2026-12-14).
              color: _ink(context).withValues(alpha: 0.62),
              fontFamily: AppTheme.fontFamily,
            ),
            counterText: '',
            filled: true,
            fillColor: _soft(context),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 16,
            ),
            border: _border(line),
            enabledBorder: _border(line),
            disabledBorder: _border(line),
            focusedBorder: _border(accent, width: 1.6),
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
                color: KhatwaColors.danger,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.65,
                    color: KhatwaColors.danger,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
        ],
        // «No code to enter?» — the way to the member's own code, right under
        // the field they are looking at (owner, 2026-12-13). The first-run
        // question hides it: showing a new member their own code belongs in
        // Settings, not in the prompt asking for a friend's code.
        if (widget.showOwnCode)
          _Link(
            label: l10n.redeemInviteShowMine,
            onTap: _busy ? null : () => setState(() => _stage = _Stage.mine),
          ),
        SizedBox(height: widget.showOwnCode ? 4 : 12),
        KhatwaButton(
          key: const ValueKey<String>('redeemInviteAction'),
          label: l10n.redeemInviteAction,
          icon: LucideIcons.sparkles,
          expand: true,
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
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: _muted(context),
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

/// The card's tones, read from the theme so day and night both work.
Color _ink(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? KhatwaColors.darkInk
    : KhatwaColors.lightInk;

Color _muted(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? KhatwaColors.darkMuted
    : KhatwaColors.lightMuted;

Color _soft(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? KhatwaColors.darkSoft
    : KhatwaColors.lightSoft;

Color _line(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? KhatwaColors.darkLine
    : KhatwaColors.lightLine;

/// The emphasis colour: the bright emerald on a dark card, the deep one on a
/// light card (the same pair every other screen uses).
Color _accent(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? KhatwaColors.emeraldDark
    : KhatwaColors.emerald;

/// The code's own pane: a soft surface with a hairline, on the card.
class _CodePane extends StatelessWidget {
  const _CodePane({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    decoration: BoxDecoration(
      color: _soft(context),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: _line(context)),
    ),
    child: child,
  );
}

/// A text action inside the modal — the two ways between its faces.
///
/// Underlined and in the theme's **primary** colour, on purpose: the first
/// version used a fixed emerald that sat too close to the dark card (owner's
/// report, 2026-12-14 — the two links read as disabled in dark mode, while they
/// were fine in light). `colorScheme.primary` is the app's emerald pair, one
/// per brightness, so its contrast is every other accent's, and
/// the underline is what makes it look like something to press.
class _Link extends StatelessWidget {
  const _Link({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        // A minimum, never a fixed height: a wrapped label grows the control.
        minimumSize: const Size.fromHeight(38),
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        foregroundColor: primary,
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: onTap == null ? primary.withValues(alpha: 0.45) : primary,
          decoration: TextDecoration.underline,
          decorationColor: onTap == null
              ? primary.withValues(alpha: 0.45)
              : primary,
          decorationThickness: 1.4,
          height: 1.5,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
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
          style: TextStyle(
            fontSize: 12.5,
            color: _muted(context),
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
      TextButton(
        onPressed: onAction,
        child: Text(
          action,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: _accent(context),
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
    ],
  );
}
