import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The one update dialog — the app's own design (HTML v24
/// `.sheet.update-modal` + `renderUpdate`), driven by the real update
/// feature (`UpdateGate` + `UpdateController`), never by a stub.
///
/// Two states, exactly like the HTML:
/// * available — sparkles medallion, "وصل تحديث جديد لخطوة", the
///   version route (current → new in one bordered box), the
///   "ما الجديد" box (grouped notes, scrollable, max 240px), then
///   "لاحقاً" / "حدّث الآن".
/// * latest — badge-check medallion, "أنت على أحدث إصدار", a single
///   "تم" button.
///
/// The check itself lives in the update feature: the Settings row spins
/// while it runs, and `UpdateGate` presents this dialog for the result —
/// so there is exactly ONE update window in the whole app.
class UpdateDialog {
  UpdateDialog._();

  static Future<void> show(
    BuildContext context, {
    required String currentVersion,
    required String newVersion,
    required String whatsNew,
    required Future<bool> Function() onUpdate,
    required Future<bool> Function() onTelegram,
  }) {
    final l10n = AppLocalizations.of(context);
    return _showBlurredDialog(
      context,
      child: _UpdateShell(
        icon: LucideIcons.sparkles,
        title: l10n.updateAvailableTitle,
        sub: l10n.updateAvailableSub,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _VersionRoute(
              currentLabel: l10n.currentVersion,
              currentVersion: currentVersion,
              newLabel: l10n.newVersion,
              newVersion: newVersion,
            ),
            const SizedBox(height: 16),
            _WhatsNewBox(whatsNew: whatsNew),
          ],
        ),
        actions: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  flex: 10,
                  child: _UpdateGhostButton(
                    label: l10n.later,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  flex: 14,
                  child: _UpdatePrimaryButton(
                    label: l10n.updateNow,
                    icon: LucideIcons.download,
                    onPressed: () async {
                      // One tap opens the APK download directly — the real
                      // manifest's URL, via the update controller. No
                      // intermediate Release page.
                      final opened = await onUpdate();
                      if (!context.mounted) return;
                      // A download link that will not open keeps the dialog
                      // where it is: the channel button below is the way out,
                      // and closing on failure is what would take it away.
                      if (opened) {
                        Navigator.of(context).pop();
                        return;
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.updateLaunchFailed)),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Always here, never only after a failure (owner, 2026-12-16d):
            // whether `github.com` is reachable on the member's own connection
            // is not something this app can know.
            _UpdateGhostButton(
              label: l10n.updateTelegram,
              hint: l10n.updateTelegramHint,
              icon: LucideIcons.send,
              onPressed: () async {
                final opened = await onTelegram();
                if (!context.mounted || opened) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(l10n.updateLaunchFailed)),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// HTML `renderUpdate("latest")`.
  static Future<void> showLatest(
    BuildContext context, {
    required String currentVersion,
  }) {
    final l10n = AppLocalizations.of(context);
    return _showBlurredDialog(
      context,
      child: _UpdateShell(
        icon: LucideIcons.badgeCheck,
        title: l10n.updateLatestTitle,
        sub: l10n.updateLatestSub(currentVersion),
        actions: Row(
          children: <Widget>[
            Expanded(
              child: _UpdatePrimaryButton(
                label: l10n.done,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The dialog scrim: dimmed (HTML `.overlay`: rgba(5,20,15,.55)), the same
  /// scrim as the centred confirm popups. The dim fades with the page but the
  /// card alone scales, so dismissing never looks like the dark scrim shrinking
  /// into the screen; the light-mode dim is lighter, so it does not read as a
  /// black screen over a light page.
  static Future<void> _showBlurredDialog(
    BuildContext context, {
    required Widget child,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: AppLocalizations.of(context).cancel,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, animation, secondaryAnimation) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOut,
        );
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: ColoredBox(
                color: isDark
                    ? const Color(0x9905140F)
                    : const Color(0x5905140F),
              ),
            ),
            Center(
              // A transparency Material: without one, every Text in the
              // dialog inherits Flutter's yellow, double-underlined error
              // style (see showKhatwaBusy).
              child: Material(
                type: MaterialType.transparency,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
                  child: child,
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        );
      },
    );
  }
}

/// The dialog shell — HTML `.sheet.update-modal`: centred, radius
/// 28, padding 22/20/18, one clear title, buttons stay put.
///
/// The card is capped at 85% of the screen and its *body* scrolls, so a third
/// button (the release channel) and a long "ما الجديد" can never overflow it —
/// on a short phone, or at a large system font, the middle moves instead.
class _UpdateShell extends StatelessWidget {
  const _UpdateShell({
    required this.icon,
    required this.title,
    required this.sub,
    required this.actions,
    this.body,
  });

  final IconData icon;
  final String title;
  final String sub;
  final Widget? body;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final body = this.body;
    return Dialog(
      backgroundColor: card,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 360,
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        // The whole card scrolls inside its cap: at a large system font on a
        // short phone, the dialog moves instead of painting overflow stripes.
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // HTML `.update-ic`: soft rounded square, emerald icon.
                Align(
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: soft,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, size: 24, color: pri),
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    height: 1.35,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 4),
                Align(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: Text(
                      sub,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.6,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ),
                ),
                if (body != null) ...<Widget>[const SizedBox(height: 2), body],
                const SizedBox(height: 12),
                actions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Current → new version in one bordered box (HTML `.ver-route`):
/// two version boxes with a soft arrow circle between them.
class _VersionRoute extends StatelessWidget {
  const _VersionRoute({
    required this.currentLabel,
    required this.currentVersion,
    required this.newLabel,
    required this.newVersion,
  });

  final String currentLabel;
  final String currentVersion;
  final String newLabel;
  final String newVersion;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? KhatwaColors.darkBackground
        : KhatwaColors.lightBackground;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final goldText = isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _VersionBox(
              label: currentLabel,
              version: currentVersion,
              labelColor: muted,
              versionColor: ink,
            ),
          ),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Icon(LucideIcons.arrowLeft, size: 18, color: pri),
          ),
          Expanded(
            child: _VersionBox(
              label: newLabel,
              version: newVersion,
              labelColor: goldText,
              versionColor: pri,
            ),
          ),
        ],
      ),
    );
  }
}

class _VersionBox extends StatelessWidget {
  const _VersionBox({
    required this.label,
    required this.version,
    required this.labelColor,
    required this.versionColor,
  });

  final String label;
  final String version;
  final Color labelColor;
  final Color versionColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: labelColor,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
        const SizedBox(height: 2),
        // A version is one unbreakable string: at a large system font it scales
        // down instead of pushing its box out of the route.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            version,
            textDirection: TextDirection.ltr,
            maxLines: 1,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              height: 1.25,
              color: versionColor,
              fontFamily: AppTheme.fontFamily,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// "ما الجديد" box (HTML `.whats-new`): header row with a gold
/// sparkles icon + "مرّر لقراءة الكل", then the grouped notes
/// scrolling inside their own box (max 240px) while title and
/// buttons stay put. [whatsNew] is the plain-text release notes
/// (l10n.updateNotes): sections separated by a blank line, each
/// starting with its heading line, items as "• …" lines.
class _WhatsNewBox extends StatelessWidget {
  const _WhatsNewBox({required this.whatsNew});

  final String whatsNew;

  List<({String heading, List<String> items})> _parse() {
    final sections = <({String heading, List<String> items})>[];
    for (final block in whatsNew.split('\n\n')) {
      final lines = block
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;
      final items = <String>[];
      for (final line in lines.skip(1)) {
        items.add(line.startsWith('•') ? line.substring(1).trim() : line);
      }
      sections.add((heading: lines.first, items: items));
    }
    return sections;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark
        ? KhatwaColors.darkBackground
        : KhatwaColors.lightBackground;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final sections = _parse();
    // "مرّر لقراءة الكل" is a nicety, not information: at a large system
    // font it would crowd the heading out of its own row (and a
    // self-wrapping Arabic word reads badly), so it simply gives way.
    // Nothing overflows — the rule the whole app follows.
    final showScrollHint = MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 6),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                LucideIcons.sparkles,
                size: 17,
                color: KhatwaColors.gold,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  l10n.whatsNewTitle,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              if (showScrollHint)
                Flexible(
                  child: Text(
                    l10n.whatsNewScrollHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          Divider(height: 1, color: line),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(2, 11, 12, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (int s = 0; s < sections.length; s++) ...<Widget>[
                    if (s > 0) const SizedBox(height: 13),
                    Text(
                      sections[s].heading,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: pri,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 7),
                    for (final String item in sections[s].items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Container(
                              width: 6,
                              height: 6,
                              margin: const EdgeInsets.only(top: 8),
                              decoration: const BoxDecoration(
                                color: KhatwaColors.gold,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.75,
                                  color: ink,
                                  fontFamily: AppTheme.fontFamily,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Primary update button (HTML `.btn.primary`): emerald bg, white
/// text (dark: #07332B), radius 16, min-height 54, flat — no shadow.
class _UpdatePrimaryButton extends StatelessWidget {
  const _UpdatePrimaryButton({
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final fg = isDark ? const Color(0xFF07332B) : Colors.white;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48, maxHeight: 96),
      child: Material(
        color: pri,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(icon, size: 18, color: fg),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: fg,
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
}

/// Ghost button (HTML `.btn.ghost`): card bg, 1px line border,
/// ink text, radius 16, min-height 54.
///
/// An [icon] puts a glyph before the label (the release channel's paper plane);
/// a [hint] is one small muted line *under* the button, saying what the door is
/// for without turning it into an error message.
class _UpdateGhostButton extends StatelessWidget {
  const _UpdateGhostButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.hint,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? icon;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final hint = this.hint;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          // A minimum, never a fixed height: a busy or wrapping label grows the
          // control instead of spilling out of it.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, maxHeight: 96),
            child: Material(
              color: card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: line),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (icon != null) ...<Widget>[
                        Icon(icon, size: 18, color: ink),
                        const SizedBox(width: 7),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
            child: Text(
              hint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.6,
                color: muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
      ],
    );
  }
}
