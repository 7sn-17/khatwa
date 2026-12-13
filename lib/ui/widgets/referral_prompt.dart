import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/permission_prompt_provider.dart';
import 'package:khatwa/logic/providers/referral_provider.dart';
import 'package:khatwa/ui/widgets/code_input.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Asks the member for an invitation code — **once, at the start of the first
/// session**, after the two permission prompts (owner, 2026-12-13).
///
/// The order is the point: a member signs in, says yes or no to notifications,
/// and only then is asked about a code. «تخطي» ends it for good — a member who
/// said no is never asked again, and a member who was invited can still enter
/// one from their Profile or the invitations board.
Future<void> presentReferralPrompt(BuildContext context, WidgetRef ref) async {
  final store = ref.read(permissionPromptStoreProvider);
  if (store.referralShown()) return;
  await store.setReferralShown(true);
  if (!context.mounted) return;

  final l10n = AppLocalizations.of(context);
  final linked = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Theme.of(context).brightness == Brightness.dark
        ? const Color(0x9905140F)
        : const Color(0x5905140F),
    builder: (_) => const _ReferralPromptDialog(),
  );

  if (linked != true || !context.mounted) return;
  // The celebration happens after the window closes, so it is the whole screen
  // that says «تمّت الدعوة» rather than a dialog that then vanishes.
  KhatwaSuccessFx.show(
    context,
    icon: LucideIcons.gift,
    title: l10n.referralSuccessTitle,
    detail: l10n.referralSuccessBody(AppConstants.referralPointsEach),
  );
}

class _ReferralPromptDialog extends ConsumerStatefulWidget {
  const _ReferralPromptDialog();

  @override
  ConsumerState<_ReferralPromptDialog> createState() =>
      _ReferralPromptDialogState();
}

class _ReferralPromptDialogState extends ConsumerState<_ReferralPromptDialog> {
  final TextEditingController _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// The one sentence for a refusal, in the member's own words — never a code.
  String _sentence(AppLocalizations l10n, ReferralEntryStatus status) =>
      switch (status) {
        ReferralEntryStatus.invalid => l10n.referralErrorInvalid,
        ReferralEntryStatus.ownCode => l10n.referralErrorOwn,
        ReferralEntryStatus.alreadyReferred => l10n.referralErrorAlready,
        _ => l10n.referralErrorGeneric,
      };

  Future<void> _submit() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final code = _code.text.trim();
    if (code.length != AppConstants.referralCodeLength) {
      setState(() => _error = l10n.referralErrorInvalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref.read(referralEntryProvider.notifier).enter(code);
    if (!mounted) return;
    switch (result.status) {
      case ReferralEntryStatus.linked:
        Navigator.of(context).pop(true);
      case ReferralEntryStatus.queued:
        // Nothing is lost: the code is on the device and lands by itself.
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
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : Colors.white;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;

    return PopScope(
      canPop: false,
      // A real default text style, with nothing painted: without it every Text
      // in a dialog page gets Flutter's error style (the yellow double
      // underline).
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            constraints: const BoxConstraints(maxWidth: 380),
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: line),
            ),
            child: KhatwaDialogBody(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(LucideIcons.gift, size: 22, color: pri),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.referralPromptTitle,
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
                    l10n.referralPromptBody(AppConstants.referralPointsEach),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.8,
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _code,
                    autofocus: true,
                    enabled: !_busy,
                    textCapitalization: TextCapitalization.characters,
                    keyboardType: TextInputType.text,
                    inputFormatters: <TextInputFormatter>[
                      CodeTextInputFormatter(
                        length: AppConstants.referralCodeLength,
                      ),
                    ],
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => _submit(),
                    maxLength: AppConstants.referralCodeLength,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    cursorColor: pri,
                    decoration: InputDecoration(
                      hintText: l10n.referralCodeFieldHint,
                      counterText: '',
                      filled: true,
                      fillColor: isDark
                          ? Theme.of(context).cardColor
                          : Theme.of(context).scaffoldBackgroundColor,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 15,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: line, width: 1.5),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: line, width: 1.5),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: BorderSide(color: pri, width: 1.5),
                      ),
                    ),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      _error!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.6,
                        color: KhatwaColors.danger,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  KhatwaButton(
                    label: l10n.referralPromptConfirm,
                    busy: _busy,
                    busyLabel: l10n.referralPromptConfirm,
                    expand: true,
                    onPressed: _submit,
                  ),
                  const SizedBox(height: 6),
                  // Skipping is a first-class answer: it ends the question for
                  // good, and the member can still enter a code later from
                  // their Profile.
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: SizedBox(
                      width: double.infinity,
                      child: Text(
                        l10n.referralPromptSkip,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
