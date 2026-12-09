import 'dart:convert';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The latest Khatwa release on GitHub, as the real update check
/// reports it: the version comes from the release tag (e.g. tag
/// "v0.3.2" → version "0.3.2") and "ما الجديد" from the release
/// body. The direct APK link is [AppConstants.directDownloadUrl]
/// (releases/latest/download/Khatwa.apk) — no intermediate Release
/// page. NOTE: this needs `http` in the real repo's pubspec
/// (`http: ^1.6.0`); it is only a transitive dependency of this
/// preview package.
class KhatwaRelease {
  const KhatwaRelease({required this.version, required this.whatsNew});

  final String version;
  final String whatsNew;
}

/// Fetches the latest release from GitHub
/// (`GET /repos/7sn-17/khatwa/releases/latest`). Returns null when
/// the check fails — no network, no releases yet, a non-200
/// response, or an unparsable tag — so the caller can show the
/// "تعذّر التحقق" feedback instead of a fake version.
Future<KhatwaRelease?> fetchLatestKhatwaRelease() async {
  try {
    final response = await http
        .get(
          Uri.parse(
            'https://api.github.com/repos/7sn-17/khatwa/releases/latest',
          ),
          headers: <String, String>{'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return null;
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final tag = (json['tag_name'] as String? ?? '').trim();
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    if (version.isEmpty) return null;
    final whatsNew = (json['body'] as String? ?? '').trim();
    return KhatwaRelease(version: version, whatsNew: whatsNew);
  } on Exception catch (_) {
    return null;
  }
}

/// Compares two dotted versions ("0.3.2" vs "1.0.0"): negative if
/// [a] is older, 0 if equal, positive if [a] is newer. Non-numeric
/// segments compare as 0; a missing segment counts as 0.
int compareVersions(String a, String b) {
  final pa = a.split('.').map((part) => int.tryParse(part) ?? 0).toList();
  final pb = b.split('.').map((part) => int.tryParse(part) ?? 0).toList();
  final length = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < length; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// Update check + update dialog — faithful to the HTML prototype
/// (v24 `.sheet.update-modal` + `renderUpdate`).
///
/// Two states, exactly like the HTML:
/// * available — sparkles medallion, "وصل تحديث جديد لخطوة", the
///   version route (current → new in one bordered box), the
///   "ما الجديد" box (header + scrollable grouped notes, max 240px),
///   then two buttons in a 1fr / 1.4fr grid: "لاحقاً" (ghost) and
///   "حدّث الآن" (primary, direct APK download link).
/// * latest — badge-check medallion, "أنت على أحدث إصدار", one
///   primary "تم" button.
///
/// The check itself lives in the pressed row (see ProfileScreen):
/// the row's own icon spins while badge / value / chevron hide, and
/// only the result opens this dialog — no intermediate window.
///
/// NOTE: the HTML also contains a "downloading" state with a
/// progress bar, but nothing ever calls it (`renderUpdate` is only
/// ever invoked with "available" / "latest", and "حدّث الآن" is a
/// plain direct-download link) — so no simulated download is built
/// here either. Tapping "حدّث الآن" starts the APK download
/// directly, with no intermediate Release page in between.
class UpdateDialog {
  UpdateDialog._();

  static Future<void> show(
    BuildContext context, {
    required String currentVersion,
    required String newVersion,
    required String whatsNew,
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
        actions: <Widget>[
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
                // One tap starts the APK download directly, with no
                // intermediate Release page in between.
                await launchUrl(
                  Uri.parse(AppConstants.directDownloadUrl),
                  mode: LaunchMode.externalApplication,
                );
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          ),
        ],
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
        actions: <Widget>[
          Expanded(
            child: _UpdatePrimaryButton(
              label: l10n.done,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }

  /// The dialog scrim: dimmed + blurred (HTML `.overlay`:
  /// rgba(5,20,15,.55) + blur 3px), the same scrim as the centred
  /// confirm popups. `showDialog` has no blur, so this uses
  /// [showGeneralDialog] with a fade + scale-in transition.
  static Future<void> _showBlurredDialog(
    BuildContext context, {
    required Widget child,
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: AppLocalizations.of(context).cancel,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                child: Container(color: const Color(0x8C05140F)),
              ),
            ),
            Center(child: child),
          ],
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOut,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}

/// The dialog shell — HTML `.sheet.update-modal`: centred, radius
/// 28, padding 22/20/18, one clear title, buttons stay put.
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
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Dialog(
      backgroundColor: card,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // HTML `.update-ic`: 58px, radius 19, soft bg, emerald icon.
            Align(
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(19),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 27, color: pri),
              ),
            ),
            const SizedBox(height: 11),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                height: 1.5,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 5),
            Align(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Text(
                  sub,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.7,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ),
            if (body != null) ...<Widget>[const SizedBox(height: 4), body!],
            const SizedBox(height: 14),
            Row(children: actions),
          ],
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
        Text(
          version,
          textDirection: TextDirection.ltr,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            height: 1.25,
            color: versionColor,
            fontFamily: AppTheme.fontFamily,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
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
              Text(
                l10n.whatsNewScrollHint,
                style: TextStyle(
                  fontSize: 11,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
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
    return SizedBox(
      height: 54,
      child: Material(
        color: pri,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 7),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ghost button (HTML `.btn.ghost`): card bg, 1px line border,
/// ink text, radius 16, min-height 54.
class _UpdateGhostButton extends StatelessWidget {
  const _UpdateGhostButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    return SizedBox(
      height: 54,
      child: Material(
        color: card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The "check for updates" button used on the Settings screen.
///
/// While the check runs, the button itself shows the loading
/// indicator. When [onCheck] completes, the update dialog opens.
class UpdateCheckButton extends StatefulWidget {
  const UpdateCheckButton({
    super.key,
    required this.currentVersion,
    required this.newVersion,
    required this.whatsNew,
    this.onCheck,
  });

  final String currentVersion;
  final String newVersion;
  final String whatsNew;

  /// The real release check lives in [fetchLatestKhatwaRelease]
  /// (GitHub latest release); pass its result here when the button
  /// is used with live data. Until it is wired, the dialog opens
  /// with the values passed to this widget.
  final Future<void> Function()? onCheck;

  @override
  State<UpdateCheckButton> createState() => _UpdateCheckButtonState();
}

class _UpdateCheckButtonState extends State<UpdateCheckButton> {
  bool _checking = false;

  Future<void> _onPressed() async {
    if (_checking) return;
    setState(() => _checking = true);
    await widget.onCheck?.call();
    if (!mounted) return;
    setState(() => _checking = false);
    await UpdateDialog.show(
      context,
      currentVersion: widget.currentVersion,
      newVersion: widget.newVersion,
      whatsNew: widget.whatsNew,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pri = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return SizedBox(
      height: 52,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: _checking ? null : _onPressed,
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: pri, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: _checking
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(LucideIcons.refreshCw, size: 20, color: pri),
                  const SizedBox(width: 8),
                  Text(
                    l10n.checkForUpdates,
                    style: TextStyle(color: pri, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
      ),
    );
  }
}
