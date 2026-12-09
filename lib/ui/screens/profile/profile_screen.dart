import 'dart:async';

import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/placeholder/placeholder_data.dart';
import 'package:khatwa/ui/screens/about/about_screen.dart';
import 'package:khatwa/ui/screens/statistics/statistics_screen.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/update_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

// DEMO values only, aligned to the HTML prototype seed
// (streak 24, 486 pages read, 2460 TOTAL points, 0 freezes
// available, name حسن المحمد, email hassan@example.com).
// The points here are the user's TOTAL points, not today's
// ([PlaceholderData.currentUserTotalPoints], demo 2460) —
// TODO(provider): wire to the real lifetime-total points
// provider, like the Statistics screen.
// TODO(provider): wire name, email, avatar, numbers, notification setting,
// sign-out and account deletion to the repo's profile providers and
// google_sign_in logic; drop the demo values.
String _demoDisplayName() => 'حسن المحمد';
const String _demoEmail = 'hassan@example.com';
const int _demoStreak = 24;
const int _demoPagesRead = 486;
const int _demoFreezesAvailable = 0;

// The installed version. Keep in sync with the repo pubspec
// version (0.3.2 at the last check); TODO(provider): read it from
// package_info_plus in the real repo instead of hardcoding it.
// The latest version is NEVER hardcoded here — it comes from the
// real GitHub check ([fetchLatestKhatwaRelease] in update_dialog.dart).
const String _currentVersion = '0.3.2';

// Settings subtitle, WITHOUT the privacy mention: the Privacy
// screen was deleted entirely (user decision 2026-12-09), so the
// subtitle must not promise it.

/// App share text, VERBATIM from the HTML prototype's
/// `appShareText()`: title, description, then "تحميل التطبيق:" and
/// the direct APK download link — no intermediate Release page.
/// (AppConstants.shareTextAr is shorter; the HTML text is used here.)
String _appShareText() =>
    'خطوة — خطوة نحو رضا الله\n\n'
    'ورد قرآني يومي تقرأه مع رفقتك: صفحات كل يوم، سلسلة ثبات تحافظ عليها، '
    'وتشجيع متبادل على كتاب الله.\n\n'
    'تحميل التطبيق:\n${AppConstants.directDownloadUrl}';

/// Profile / Settings — faithful rebuild of the HTML prototype's
/// `#view-settings`, calmer and uncluttered.
///
/// Layout (HTML v17): subhead with back button + title/subtitle;
/// compact one-line profile (avatar letter, name, email, streak
/// chip); quick-stats strip (pages / points today / freezes, a
/// button opening Statistics); labelled card groups — المظهر
/// (sun/moon switch), نشاطي (statistics), التنبيهات
/// (wird notifications toggle), التطبيق (updates, about, share),
/// الحساب (sign out, delete account).
///
/// Every row works like the HTML: the theme switch changes the
/// theme instantly while only its knob slides; the update row
/// itself becomes the loading indicator (subtitle becomes
/// "جارٍ التحقق…", badge/value/chevron hide) and only then the
/// update window opens; share opens the native share sheet
/// directly; sign-out and delete ask in a centred square
/// confirmation popup. Tapping the profile card edits the name
/// (the handoff requires name editing; the HTML shows no edit
/// button, so the whole profile card is the affordance).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.themeNotifier});

  final ThemeModeNotifier themeNotifier;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);
  String _displayName = _demoDisplayName();
  bool _notificationsEnabled = true;
  bool _checkingUpdate = false;

  /// Result of the last real update check (null until checked):
  /// the latest release version from GitHub, and whether it is
  /// newer than [_currentVersion].
  String? _latestVersion;
  bool _updateAvailable = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;

    return KhatwaBackScope(
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
            children: <Widget>[
              _Subhead(
                title: l10n.settings,
                subtitle: l10n.settingsSubtitle,
                onBack: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(height: 8),
              _ProfileCard(
                name: _displayName,
                email: _demoEmail,
                streak: _demoStreak,
                streakLabel: l10n.daysWord,
                onTap: _editName,
              ),
              const SizedBox(height: 10),
              _QuickStats(
                pages: _demoPagesRead,
                points: PlaceholderData.currentUserTotalPoints,
                freezes: _demoFreezesAvailable,
                pagesLabel: l10n.pagesReadLabel,
                pointsLabel: l10n.totalPointsLabel,
                freezesLabel: l10n.freezeAvailableLabel,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const StatisticsScreen(),
                  ),
                ),
              ),
              _SectionLabel(label: l10n.appearance),
              _AppearanceCard(themeNotifier: widget.themeNotifier),
              _SectionLabel(label: l10n.activitySection),
              _RowsCard(
                cardColor: card,
                lineColor: line,
                children: <Widget>[
                  _SettingsRow(
                    icon: LucideIcons.trendingUp,
                    tile: _TileTone.gold,
                    title: l10n.myStatistics,
                    subtitle: l10n.myStatisticsSub,
                    value: l10n.pagesCount(_demoPagesRead),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const StatisticsScreen(),
                      ),
                    ),
                  ),
                ],
              ),
              _SectionLabel(label: l10n.alertsSection),
              _RowsCard(
                cardColor: card,
                lineColor: line,
                children: <Widget>[
                  _SettingsRow(
                    icon: LucideIcons.bell,
                    tile: _TileTone.rose,
                    title: l10n.wirdNotifications,
                    subtitle: l10n.wirdNotificationsSub,
                    trailing: _MiniSwitch(
                      value: _notificationsEnabled,
                      onChanged: (value) {
                        // DEMO: local toggle until the notifications
                        // setting is wired to the repo's provider.
                        // TODO(provider): persist through the repo's settings
                        // provider.
                        setState(() => _notificationsEnabled = value);
                      },
                    ),
                    onTap: () => setState(
                      () => _notificationsEnabled = !_notificationsEnabled,
                    ),
                  ),
                ],
              ),
              _SectionLabel(label: l10n.appSection),
              _RowsCard(
                cardColor: card,
                lineColor: line,
                children: <Widget>[
                  _SettingsRow(
                    icon: LucideIcons.refreshCw,
                    tile: _TileTone.gold,
                    title: l10n.appUpdates,
                    subtitle: _checkingUpdate
                        ? l10n.checkingUpdate
                        : l10n.appUpdatesSub,
                    // The "جديد" badge + latest version appear only
                    // after a real check found a newer release — never
                    // from a hardcoded demo version.
                    badge: _checkingUpdate || !_updateAvailable
                        ? null
                        : l10n.updateNewBadge,
                    value: _checkingUpdate
                        ? null
                        : (_latestVersion ?? _currentVersion),
                    showChevron: !_checkingUpdate,
                    // HTML `.is-checking`: the row's own icon spins
                    // while the badge / value / chevron hide — no
                    // separate spinner appears in the row.
                    spinIcon: _checkingUpdate,
                    onTap: _checkingUpdate ? null : _checkForUpdates,
                  ),
                  _SettingsRow(
                    icon: LucideIcons.info,
                    tile: _TileTone.plain,
                    title: l10n.aboutApp,
                    subtitle: l10n.aboutSub,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AboutScreen(),
                      ),
                    ),
                  ),
                  _SettingsRow(
                    icon: LucideIcons.share2,
                    tile: _TileTone.plain,
                    title: l10n.shareApp,
                    subtitle: l10n.shareAppSub,
                    showChevron: false,
                    onTap: () => unawaited(
                      SharePlus.instance.share(
                        ShareParams(text: _appShareText()),
                      ),
                    ),
                  ),
                ],
              ),
              _SectionLabel(label: l10n.accountSection),
              _RowsCard(
                cardColor: card,
                lineColor: line,
                children: <Widget>[
                  _SettingsRow(
                    icon: LucideIcons.logOut,
                    tile: _TileTone.plain,
                    title: l10n.signOut,
                    showChevron: false,
                    onTap: _signOut,
                  ),
                  _SettingsRow(
                    icon: LucideIcons.trash2,
                    tile: _TileTone.danger,
                    title: l10n.deleteAccount,
                    subtitle: l10n.deleteAccountSub,
                    danger: true,
                    showChevron: false,
                    onTap: _deleteAccount,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Real update check: fetch the latest release from GitHub and
  /// compare its tag version with the installed version. The row
  /// itself is the loader while the check runs (its icon spins,
  /// badge / value / chevron hide); only the result opens the
  /// update window — no intermediate window. A failed check shows
  /// an error toast instead of a fake version.
  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final started = DateTime.now();
    final latest = await fetchLatestKhatwaRelease();
    // Keep the row spinning at least ~950ms, like the HTML.
    final elapsed = DateTime.now().difference(started);
    if (elapsed < const Duration(milliseconds: 950)) {
      await Future<void>.delayed(const Duration(milliseconds: 950) - elapsed);
    }
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    if (latest == null) {
      KhatwaToast.show(
        context,
        title: l10n.updateCheckFailedTitle,
        detail: l10n.updateCheckFailedDetail,
        type: ToastType.error,
      );
      return;
    }
    if (compareVersions(latest.version, _currentVersion) > 0) {
      setState(() {
        _updateAvailable = true;
        _latestVersion = latest.version;
      });
      await UpdateDialog.show(
        context,
        currentVersion: _currentVersion,
        newVersion: latest.version,
        whatsNew: latest.whatsNew.isEmpty
            ? l10n.updateNoNotesDetail
            : latest.whatsNew,
      );
    } else {
      // HTML `renderUpdate("latest")`: "أنت على أحدث إصدار".
      setState(() {
        _updateAvailable = false;
        _latestVersion = latest.version;
      });
      await UpdateDialog.showLatest(context, currentVersion: _currentVersion);
    }
  }

  Future<void> _editName() async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController(text: _displayName);
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(l10n.edit),
          content: TextField(
            controller: controller,
            decoration: InputDecoration(
              labelText: l10n.displayName,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.cancel),
            ),
            ElevatedButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: Text(l10n.save),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result != null && result.isNotEmpty) {
      // DEMO: local name until the profile provider is wired.
      // TODO(provider): save through the repo's profile provider.
      setState(() => _displayName = result);
    }
  }

  Future<void> _signOut() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showKhatwaConfirm(
      context,
      icon: LucideIcons.logOut,
      title: l10n.signOut,
      message: l10n.signOutMessage,
      confirmLabel: l10n.yesSignOut,
      cancelLabel: l10n.cancel,
      // HTML `confirmAction` for sign-out: the confirm button is
      // danger-red (only the "primary" tone is emerald).
      danger: true,
    );
    if (confirmed != true) return;
    // DEMO: no real sign-out is wired yet (google_sign_in lives in
    // the repo) — the HTML demo feedback instead. TODO(provider): wire to the
    // repo's google_sign_in sign-out logic.
    if (!mounted) return;
    KhatwaSuccessFx.show(
      context,
      icon: LucideIcons.logOut,
      title: l10n.signedOutTitle,
      detail: l10n.signedOutDemoDetail,
      tone: FxTone.ice,
    );
  }

  Future<void> _deleteAccount() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showKhatwaConfirm(
      context,
      icon: LucideIcons.trash2,
      title: l10n.deleteAccountTitle,
      message: l10n.deleteAccountMessage,
      confirmLabel: l10n.yesDeleteAccount,
      cancelLabel: l10n.cancel,
      danger: true,
    );
    if (confirmed != true) return;
    // DEMO: no real deletion is wired yet — the HTML demo feedback
    // instead. TODO(provider): wire to the repo's account-deletion logic.
    if (!mounted) return;
    KhatwaSuccessFx.show(
      context,
      icon: LucideIcons.trash2,
      title: l10n.accountDeletedTitle,
      detail: l10n.accountDeletedDemoDetail,
      tone: FxTone.danger,
    );
  }
}

/// Sub-screen header: back button + title + subtitle, like the
/// HTML `.subhead` (back chevron points right in RTL).
class _Subhead extends StatelessWidget {
  const _Subhead({
    required this.title,
    required this.subtitle,
    required this.onBack,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 44,
            height: 44,
            child: Material(
              color: card,
              shape: CircleBorder(side: BorderSide(color: line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onBack,
                child: Icon(LucideIcons.chevronRight, size: 22, color: ink),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: muted,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact one-line profile: avatar letter, name, email, streak
/// chip — the HTML `.prof-slim` (54px avatar, 2px gold border).
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.name,
    required this.email,
    required this.streak,
    required this.streakLabel,
    required this.onTap,
  });

  final String name;
  final String email;
  final int streak;
  final String streakLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    return Material(
      color: card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: <Widget>[
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  // Dark: solid primary fill is bright #4CC5A5 with
                  // #07332B letter (HTML dark --pri); dark emerald
                  // with a white letter is the light-mode treatment.
                  color: isDark
                      ? KhatwaColors.emeraldDark
                      : KhatwaColors.emerald,
                  border: Border.all(
                    color: KhatwaColors.goldTextDark,
                    width: 2,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  name.characters.first,
                  style: TextStyle(
                    color: isDark ? const Color(0xFF07332B) : Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: 12,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? KhatwaColors.goldSoftDark
                      : KhatwaColors.goldSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      LucideIcons.flame,
                      size: 15,
                      color: isDark
                          ? KhatwaColors.goldTextDark
                          : KhatwaColors.goldText,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '$streak $streakLabel',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: isDark
                            ? KhatwaColors.goldTextDark
                            : KhatwaColors.goldText,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quick-stats strip: three numbers with dividers, a button that
/// opens Statistics — the HTML `.quick-stats`.
class _QuickStats extends StatefulWidget {
  const _QuickStats({
    required this.pages,
    required this.points,
    required this.freezes,
    required this.pagesLabel,
    required this.pointsLabel,
    required this.freezesLabel,
    required this.onTap,
  });

  final int pages;
  final int points;
  final int freezes;
  final String pagesLabel;
  final String pointsLabel;
  final String freezesLabel;
  final VoidCallback onTap;

  @override
  State<_QuickStats> createState() => _QuickStatsState();
}

class _QuickStatsState extends State<_QuickStats> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final cells = <({String value, String label})>[
      (value: '${widget.pages}', label: widget.pagesLabel),
      (value: '${widget.points}', label: widget.pointsLabel),
      (value: '${widget.freezes}', label: widget.freezesLabel),
    ];
    return AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: const Duration(milliseconds: 130),
      child: Material(
        color: soft,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (value) => setState(() => _pressed = value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
            child: Row(
              children: <Widget>[
                for (int i = 0; i < cells.length; i++) ...<Widget>[
                  if (i > 0) Container(width: 1, height: 32, color: line),
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        Text(
                          cells[i].value,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          cells[i].label,
                          style: TextStyle(
                            fontSize: 11,
                            color: muted,
                            fontFamily: AppTheme.fontFamily,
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
      ),
    );
  }
}

/// Endlessly spinning wrapper (HTML `spinGo .8s linear infinite`).
class _Spin extends StatefulWidget {
  const _Spin({required this.child});

  final Widget child;

  @override
  State<_Spin> createState() => _SpinState();
}

class _SpinState extends State<_Spin> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(turns: _controller, child: widget.child);
  }
}

/// Small muted section label — the HTML `.set-label`.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 7),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

/// Card holding a group of settings rows — the HTML `.rows`.
class _RowsCard extends StatelessWidget {
  const _RowsCard({
    required this.cardColor,
    required this.lineColor,
    required this.children,
  });

  final Color cardColor;
  final Color lineColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        border: Border.all(color: lineColor),
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          for (int i = 0; i < children.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, color: lineColor),
            children[i],
          ],
        ],
      ),
    );
  }
}

enum _TileTone { plain, gold, blue, rose, danger }

/// One settings row — the HTML `.setrow`: 34px icon tile, title,
/// subtitle, optional gold badge / value pill, chevron or custom
/// trailing. Press feedback is a light fade (InkWell highlight),
/// no long rectangle with borders.
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.tile,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
    this.badge,
    this.trailing,
    this.showChevron = true,
    this.danger = false,
    this.spinIcon = false,
  });

  final IconData icon;
  final _TileTone tile;
  final String title;
  final String? subtitle;
  final String? value;
  final String? badge;
  final Widget? trailing;
  final bool showChevron;
  final bool danger;

  /// While true the tile icon spins (HTML `.is-checking .sic .m`:
  /// `spinGo .8s linear infinite`) — the update row's own loader.
  final bool spinIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    // HTML dark danger text/icon: #E08A82 — plain danger (#C4443B)
    // on a dark card is ~3.3:1, too dim for the "حذف الحساب" title
    // and its tile icon.
    final dangerFg = isDark ? const Color(0xFFE08A82) : KhatwaColors.danger;
    final tileColors = _tileColors(isDark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: KhatwaColors.emerald.withValues(alpha: 0.08),
        highlightColor: soft.withValues(alpha: 0.6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          child: Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: tileColors.$1,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: spinIcon
                    ? _Spin(child: Icon(icon, size: 18, color: tileColors.$2))
                    : Icon(icon, size: 18, color: tileColors.$2),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: danger ? dangerFg : ink,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 1),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: muted,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (badge != null) ...<Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: KhatwaColors.gold,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF231A05),
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (value != null) ...<Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: soft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    value!,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              if (trailing != null)
                trailing!
              else if (showChevron)
                Icon(LucideIcons.chevronLeft, size: 16, color: muted),
            ],
          ),
        ),
      ),
    );
  }

  (Color, Color) _tileColors(bool isDark) {
    switch (tile) {
      case _TileTone.gold:
        return (
          isDark ? KhatwaColors.goldSoftDark : KhatwaColors.goldSoft,
          isDark ? KhatwaColors.goldTextDark : KhatwaColors.goldText,
        );
      case _TileTone.blue:
        return (
          isDark ? const Color(0xFF173044) : const Color(0xFFE3EEF7),
          isDark ? const Color(0xFF8FC3E8) : const Color(0xFF2F6FA3),
        );
      case _TileTone.rose:
        return (
          isDark ? const Color(0xFF331A16) : const Color(0xFFFBE9E7),
          isDark ? const Color(0xFFF0A49C) : const Color(0xFFB04A41),
        );
      case _TileTone.danger:
        return (
          isDark ? const Color(0xFF331A16) : const Color(0xFFFDECEA),
          // HTML dark danger icon: #E08A82 (see build's dangerFg).
          isDark ? const Color(0xFFE08A82) : KhatwaColors.danger,
        );
      case _TileTone.plain:
        return (
          isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft,
          isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald,
        );
    }
  }
}

/// Appearance row: label + state + the sun/moon switch — the
/// HTML `.appearance` (padding 12/14, radius 18).
class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard({required this.themeNotifier});

  final ThemeModeNotifier themeNotifier;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final l10n = AppLocalizations.of(context);
    return Container(
      decoration: BoxDecoration(
        color: card,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(18),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.appearance,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
                const SizedBox(height: 2),
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: themeNotifier,
                  builder: (context, mode, _) {
                    return Text(
                      mode == ThemeMode.dark ? l10n.nightMode : l10n.dayMode,
                      style: TextStyle(
                        fontSize: 12,
                        color: muted,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          _ThemeSwitch(themeNotifier: themeNotifier),
        ],
      ),
    );
  }
}

/// Sun/moon switch — the HTML `.theme-switch`.
///
/// 72×42 track: gold gradient in light mode, dark green gradient
/// with stars in dark mode. The 34px knob slides 30px (320ms,
/// springy curve) while the sun fades/rotates out and the moon
/// fades/rotates in. The theme itself swaps instantly on tap —
/// no fill/circle-expand animation, no lag.
class _ThemeSwitch extends StatefulWidget {
  const _ThemeSwitch({required this.themeNotifier});

  final ThemeModeNotifier themeNotifier;

  @override
  State<_ThemeSwitch> createState() => _ThemeSwitchState();
}

class _ThemeSwitchState extends State<_ThemeSwitch> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: widget.themeNotifier,
      builder: (context, mode, _) {
        final isDark = mode == ThemeMode.dark;
        return GestureDetector(
          key: const ValueKey<String>('themeSwitch'),
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: () => widget.themeNotifier.setDark(!isDark),
          child: Semantics(
            button: true,
            label: AppLocalizations.of(context).dayNight,
            child: AnimatedScale(
              scale: _pressed ? 0.96 : 1.0,
              duration: const Duration(milliseconds: 150),
              child: Container(
                width: 72,
                height: 42,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? <Color>[
                            const Color(0xFF123B30),
                            const Color(0xFF0B241E),
                          ]
                        : <Color>[
                            const Color(0xFFF6E2AC),
                            const Color(0xFFEBCB7E),
                          ],
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: const Color(0xFF061E18).withValues(alpha: 0.35),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                      spreadRadius: -2,
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  children: <Widget>[
                    // Stars, visible in dark mode only.
                    AnimatedOpacity(
                      opacity: isDark ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 300),
                      child: const _Stars(),
                    ),
                    // Knob slides from the right (light) to the
                    // left (dark) — 30px, matching the HTML.
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 320),
                      curve: const Cubic(0.34, 1.3, 0.64, 1),
                      top: 4,
                      right: isDark ? 34 : 4,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isDark
                              ? const Color(0xFF1C352C)
                              : const Color(0xFFFFFDF4),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: isDark
                                  ? Colors.black.withValues(alpha: 0.45)
                                  : const Color(0xFF5A3C05)
                                        .withValues(alpha: 0.35),
                              blurRadius: 7,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            AnimatedOpacity(
                              opacity: isDark ? 0.0 : 1.0,
                              duration: const Duration(milliseconds: 220),
                              child: AnimatedRotation(
                                turns: isDark ? 0.14 : 0.0,
                                duration: const Duration(milliseconds: 280),
                                child: const Icon(
                                  LucideIcons.sun,
                                  size: 19,
                                  color: Color(0xFFB57E1E),
                                ),
                              ),
                            ),
                            AnimatedOpacity(
                              opacity: isDark ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 220),
                              child: AnimatedRotation(
                                turns: isDark ? 0.0 : -0.14,
                                duration: const Duration(milliseconds: 280),
                                child: const Icon(
                                  LucideIcons.moon,
                                  size: 19,
                                  color: Color(0xFFE7C26E),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Four tiny stars on the dark track, at the HTML's positions.
class _Stars extends StatelessWidget {
  const _Stars();

  @override
  Widget build(BuildContext context) {
    const stars = <(double, double, double, Color)>[
      (56, 11, 1.6, Color(0xFFF3E3B3)),
      (64, 22, 1.3, Color(0xFFF3E3B3)),
      (50, 27, 1.1, Color(0xFFD8E8DC)),
      (60, 33, 1.2, Color(0xFFD8E8DC)),
    ];
    return Stack(
      children: <Widget>[
        for (final (double left, double top, double size, Color color) in stars)
          Positioned(
            left: left,
            top: top,
            child: Container(
              width: size * 2,
              height: size * 2,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
          ),
      ],
    );
  }
}

/// The HTML `.switch` (46×27, 21px knob) for the notifications
/// row — smaller than a Material Switch, matching the prototype.
class _MiniSwitch extends StatelessWidget {
  const _MiniSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 46,
        height: 27,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: value
              ? (isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald)
              : (isDark ? KhatwaColors.darkLine : const Color(0xFFC9D4CF)),
        ),
        alignment: value ? Alignment.centerLeft : Alignment.centerRight,
        child: Container(
          width: 21,
          height: 21,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
