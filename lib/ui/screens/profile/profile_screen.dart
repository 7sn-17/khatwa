import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/avatar_cache.dart';
import 'package:khatwa/logic/providers/effects_controller.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/image_providers.dart';
import 'package:khatwa/logic/providers/name_cache.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/ui/screens/about/about_screen.dart';
import 'package:khatwa/ui/screens/app_admin/admin_dashboard_screen.dart';
import 'package:khatwa/ui/screens/notifications/notification_prefs_card.dart';
import 'package:khatwa/ui/screens/statistics/statistics_screen.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/image_cropper.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/referral_card.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

// The whole card is real now: the name and photo from
// `profileControllerProvider` (and Google's meanwhile), the totals from the
// ledger (`my_totals`), the freeze count from `my_freeze`, and the streak from
// the shown group's day view — a personal streak is per group (PRD §5).

// Settings subtitle, WITHOUT the privacy mention: the Privacy
// screen was deleted entirely (user decision 2026-12-09), so the
// subtitle must not promise it.

/// App share text, from the HTML prototype's `appShareText()`: title,
/// description, then "تحميل التطبيق:" and the direct APK download link — no
/// intermediate Release page. The title carries the app's current tagline
/// («خطوة صغيرة.. تبني عادة عظيمة»), which the product owner replaced on
/// 2026-12-11; the rest is the prototype's text verbatim.
/// (AppConstants.shareTextAr is shorter; the HTML text is used here.)
String _appShareText() =>
    'خطوة — خطوة صغيرة.. تبني عادة عظيمة\n\n'
    'ورد قرآني يومي تقرأه مع رفقتك: صفحات كل يوم، سلسلة ثبات تحافظ عليها، '
    'وتشجيع متبادل على كتاب الله.\n\n'
    'تحميل التطبيق:\n${AppConstants.directDownloadUrl}';

/// Profile / Settings — faithful rebuild of the HTML prototype's
/// `#view-settings`, calmer and uncluttered.
///
/// Layout (HTML v17): subhead with back button + title/subtitle;
/// compact one-line profile (avatar letter, name, email, streak
/// chip); quick-stats strip (pages / lifetime points / freezes, a
/// button opening Statistics); labelled card groups — المظهر
/// (sun/moon switch), نشاطي (statistics), التطبيق (updates, about,
/// share), الحساب (sign out, delete account).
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
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, required this.themeNotifier});

  final ThemeModeNotifier themeNotifier;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  /// Localizations for this screen's methods (build methods
  /// declare their own local `l10n`, which shadows this getter).
  AppLocalizations get l10n => AppLocalizations.of(context);

  /// True while an avatar upload is running: the avatar shows a
  /// translucent scrim and a small spinner, and ignores further taps.
  bool _uploading = false;

  /// True while the account actions are waiting on the server. The row goes
  /// dead and shows a spinner until the answer arrives, so nothing is claimed
  /// before it does.
  bool _signingOut = false;
  bool _deletingAccount = false;

  /// Pull-to-refresh: the profile card, the streak, the points and the group
  /// are re-read; nothing on this screen is painted stale.
  Future<void> _refresh() async {
    ref
      ..invalidate(profileControllerProvider)
      ..invalidate(myTotalsProvider)
      ..invalidate(myFreezeProvider)
      ..invalidate(myGroupsProvider);
    final groupId = ref.read(currentGroupProvider).value?.id;
    if (groupId != null) ref.invalidate(groupDayProvider(groupId));
    try {
      await Future.wait<Object?>(<Future<Object?>>[
        ref.read(profileControllerProvider.future),
        ref.read(myTotalsProvider.future),
        ref.read(myFreezeProvider.future),
        ref.read(myGroupsProvider.future),
        if (groupId != null) ref.read(groupDayProvider(groupId).future),
      ]);
    } on Object {
      // The cards state their own failure; the gesture only re-reads.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    // One account action at a time: while either waits on the server, both
    // rows are dead and the running one shows a spinner.
    final busy = _signingOut || _deletingAccount;
    // The real update state: the installed version comes from the package,
    // and availability from the update feature — never a hardcoded version,
    // never a stub check.
    final update = ref.watch(updateControllerProvider);
    final installed = ref.watch(installedVersionProvider).value?.label ?? '—';
    final checkingUpdate = update.isChecking;
    final latest = update.hasUpdate ? update.manifest!.versionName : null;
    // The real signed-in user: the profile row once it has loaded and
    // the Google account meanwhile (name, photo, email) — so the card
    // is never empty, never a demo value, and never crashes while the
    // profile request is loading or has failed.
    final profile = ref.watch(profileControllerProvider);
    final account = ref.watch(accountUserProvider);
    final profileData = switch (profile) {
      AsyncData(:final value) => value,
      _ => null,
    };
    // The first frame never shows the old Google name: the last saved name is
    // kept locally (the avatar's pattern), and the profile read wins the moment
    // it lands.
    final cachedName = ref.watch(nameCacheProvider);
    final name = profileData?.displayName ?? cachedName ?? account?.name ?? '';
    final email = account?.email ?? '';
    // The uploaded photo first, then the last one we showed (so a cold start
    // draws the right picture before the profile loads), then Google's.
    final avatarUrl =
        profileData?.avatarUrl ??
        ref.watch(avatarCacheProvider) ??
        account?.avatarUrl;
    // The member's own numbers, from the ledger and the freeze counter — null
    // until those reads land, so the card shows «—» rather than a 0 nobody
    // took.
    final totals = ref.watch(myTotalsProvider).value;
    final freeze = ref.watch(myFreezeProvider).value;
    // The personal streak is a **per-group** fact (PRD §5), so the badge shows
    // the streak in the group the app is currently showing; with no group there
    // is no streak, and 0 is the truth rather than a guess.
    final current = ref.watch(currentGroupProvider).value;
    var streak = 0;
    if (current != null) {
      final rows = ref.watch(groupDayProvider(current.id)).value ?? const [];
      for (final row in rows) {
        if (row.userId == account?.id) {
          streak = row.personalStreak;
          break;
        }
      }
    }

    return KhatwaBackScope(
      child: Scaffold(
        body: RefreshIndicator(
          color: KhatwaTokens.of(context).pri,
          onRefresh: _refresh,
          child: SafeArea(
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
              children: <Widget>[
                _Subhead(
                  title: l10n.settings,
                  subtitle: l10n.settingsSubtitle,
                  onBack: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(height: 8),
                _ProfileCard(
                  name: name,
                  email: email,
                  avatarUrl: avatarUrl,
                  uploading: _uploading,
                  streak: streak,
                  streakLabel: l10n.daysWord,
                  onTap: _editName,
                  onAvatarTap: _pickAvatar,
                ),
                const SizedBox(height: 10),
                // The name, the photo and the streak already draw from the
                // cache on frame 1 (this screen is cache-first by design), so
                // only the ledger-backed numbers need the gate: nothing for
                // 300 ms, then the stat skeleton — never a card full of «—».
                KhatwaLoadGate(
                  value: ref.watch(myTotalsProvider),
                  skeleton: const _StatsSkeleton(),
                  onRetry: () => ref.invalidate(myTotalsProvider),
                  builder: (context, totals) => _QuickStats(
                    pages: totals.pagesRead,
                    points: totals.points,
                    freezes: freeze?.activeFreezes,
                    khatmahs: ref
                        .watch(
                          completedKhatmahsProvider(
                            ref.watch(accountUserProvider)?.id ?? '',
                          ),
                        )
                        .value,
                    pagesLabel: l10n.pagesReadLabel,
                    pointsLabel: l10n.totalPointsLabel,
                    freezesLabel: l10n.freezeAvailableLabel,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const StatisticsScreen(),
                      ),
                    ),
                  ),
                ),
                // The invitation hub: the member's own code, who joined with
                // it, and the two things they can do with it. The very same
                // card the leaderboard's «؟» shows, so the two can never
                // disagree about the code or the count.
                const SizedBox(height: 4),
                const ReferralCard(),
                // The platform app admin's own panel — and only theirs. The
                // flag comes from the server (`my_app_admin`), so the row can
                // never appear from local state; when it cannot be read, no row
                // is drawn.
                if (ref.watch(myAppAdminProvider).value ?? false) ...<Widget>[
                  _SectionLabel(label: l10n.appAdminSection),
                  _RowsCard(
                    cardColor: card,
                    lineColor: line,
                    children: <Widget>[
                      _SettingsRow(
                        icon: LucideIcons.shieldCheck,
                        tile: _TileTone.gold,
                        title: l10n.appAdminTitle,
                        subtitle: l10n.appAdminSub,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AdminDashboardScreen(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                _SectionLabel(label: l10n.appearance),
                _AppearanceCard(themeNotifier: widget.themeNotifier),
                // Reading is a display preference like appearance: how the one
                // reader turns its pages, and how much of the mushaf is already
                // on this device. It is a setting, never a prompt: nothing here
                // ever asks the user anything.
                _SectionLabel(label: l10n.readingSection),
                _RowsCard(
                  cardColor: card,
                  lineColor: line,
                  children: const <Widget>[
                    _ReadingDirectionRow(),
                    _MushafStorageRow(),
                  ],
                ),
                // The switches themselves live here, inline, under their own
                // heading: a chevron to a sub-screen made a two-second decision
                // look like a screen of its own. The one row that stays a
                // sub-screen is «تذكيرات الورد» — the per-group time pickers.
                // No hint under it: the switches below say what they do.
                _SectionLabel(label: l10n.notifications),
                const NotificationPrefsCard(),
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
                      value: totals == null
                          ? '—'
                          : l10n.pagesCount(totals.pagesRead),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const StatisticsScreen(),
                        ),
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
                      subtitle: checkingUpdate
                          ? l10n.checkingUpdate
                          : l10n.appUpdatesSub,
                      // The "جديد" badge + the new version appear only after a
                      // real check found a newer release; otherwise the row
                      // shows the installed version (read from the package).
                      badge: checkingUpdate || latest == null
                          ? null
                          : l10n.updateNewBadge,
                      value: checkingUpdate ? null : (latest ?? installed),
                      showChevron: !checkingUpdate,
                      // HTML `.is-checking`: the row's own icon spins while the
                      // badge / value / chevron hide — no separate spinner
                      // appears in the row.
                      spinIcon: checkingUpdate,
                      onTap: checkingUpdate ? null : _checkForUpdates,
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
                      trailing: _signingOut
                          ? KhatwaSpinner(color: muted, size: 18)
                          : null,
                      onTap: busy ? null : _signOut,
                    ),
                    _SettingsRow(
                      icon: LucideIcons.trash2,
                      tile: _TileTone.danger,
                      title: l10n.deleteAccount,
                      subtitle: l10n.deleteAccountSub,
                      danger: true,
                      showChevron: false,
                      trailing: _deletingAccount
                          ? KhatwaSpinner(color: muted, size: 18)
                          : null,
                      onTap: busy ? null : _deleteAccount,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Runs a real update check through the app's update feature. The row spins
  /// while it runs, and `UpdateGate` presents the result — the release card,
  /// the "you're up to date" card, or one honest failure sentence — so
  /// Settings and the automatic check share ONE update window.
  ///
  /// It also asks the OTA channel. A newer full release wins (the patch flow
  /// steps aside by itself), otherwise a patch is downloaded and installed
  /// immediately, with its progress strip as the feedback.
  Future<void> _checkForUpdates() async {
    await ref.read(updateControllerProvider.notifier).check(force: true);
    if (!mounted) return;
    if (ref.read(updateControllerProvider).hasUpdate) return;
    unawaited(ref.read(patchControllerProvider.notifier).checkNow());
  }

  /// Opens the name-edit dialog and saves through the profile controller.
  ///
  /// The dialog waits for the server: while it saves, its button is disabled
  /// and reads «جارٍ الحفظ…», and a refusal is one short sentence inside the
  /// card with the typed name still there. Nothing is closed or claimed before
  /// the answer. The name shown before editing is the loaded profile, or the
  /// Google account while it loads — never a demo value.
  Future<void> _editName() async {
    final l10n = AppLocalizations.of(context);
    final loadedName = switch (ref.read(profileControllerProvider)) {
      AsyncData(:final value) => value?.displayName,
      _ => null,
    };
    final current = loadedName ?? ref.read(accountUserProvider)?.name ?? '';
    final rename = ref.read(profileControllerProvider.notifier).rename;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: l10n.cancel,
      // The dim belongs on the ROUTE's barrier, never painted inside the page:
      // an inner scrim swallows the outside tap, which is why this one window
      // could not be closed by tapping away while every other one could.
      barrierColor: isDark ? const Color(0x9905140F) : const Color(0x5905140F),
      // 200ms is `showGeneralDialog`'s default, so it is not passed.
      pageBuilder: (context, animation, secondaryAnimation) => _NameEditDialog(
        initial: current,
        onSave: (name) async {
          try {
            await rename(name);
            return null;
          } on Object {
            // One short, plain sentence — no error details, no codes.
            return l10n.errorGeneric;
          }
        },
      ),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: const Cubic(0.3, 1.25, 0.4, 1),
        );
        return FadeTransition(
          opacity: curved,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - curved.value)),
            child: Transform.scale(
              scale: 0.92 + 0.08 * curved.value,
              child: child,
            ),
          ),
        );
      },
    );
  }

  /// Picks a picture from the gallery and uploads it as the avatar.
  ///
  /// Cancelling does nothing. The picker result is resized to 1024px
  /// and uploaded through [imageKitServiceProvider] (the device only
  /// ever holds a short-lived signature), then saved with the profile
  /// controller. The avatar shows the upload progress and ignores
  /// further taps until it finishes.
  Future<void> _pickAvatar() async {
    if (_uploading) return;
    final l10n = AppLocalizations.of(context);
    final account = ref.read(accountUserProvider);
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      // Cancelling the picker changes nothing.
      if (picked == null || !mounted) return;
      // The member frames it first — and the circle they see in the editor is
      // the circle the avatar draws, because the file is cropped to that
      // square rather than squeezed into place afterwards.
      final original = await picked.readAsBytes();
      if (!mounted) return;
      final cropped = await showImageCropper(context, bytes: original);
      if (cropped == null || !mounted) return;
      setState(() => _uploading = true);
      final upload = await ref
          .read(imageKitServiceProvider)
          .upload(
            bytes: cropped,
            fileName:
                'avatar_${account?.id ?? 'user'}_'
                '${DateTime.now().millisecondsSinceEpoch}.png',
          );
      await ref.read(profileControllerProvider.notifier).setAvatar(upload.url);
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.avatarUpdated,
        type: ToastType.success,
        icon: LucideIcons.camera,
      );
    } on Object {
      if (!mounted) return;
      _avatarFailed(l10n);
    } finally {
      if (mounted && _uploading) setState(() => _uploading = false);
    }
  }

  /// One clean, non-technical sentence for a failed avatar upload:
  /// no HTTP code, no host, no service name reaches the user.
  void _avatarFailed(AppLocalizations l10n) {
    KhatwaToast.show(
      context,
      title: l10n.avatarUpdateFailed,
      type: ToastType.error,
      icon: LucideIcons.camera,
    );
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
    // The real sign-out. The confirm popup is gone and the row is dead with a
    // spinner until the server answers; only then does the effect play. A
    // refusal says one clean sentence and re-enables the row.
    setState(() => _signingOut = true);
    try {
      await ref.read(profileControllerProvider.notifier).signOut();
    } on Object {
      if (!mounted) return;
      setState(() => _signingOut = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
        icon: LucideIcons.logOut,
      );
      return;
    }
    if (!mounted) return;
    setState(() => _signingOut = false);
    KhatwaSuccessFx.show(
      context,
      icon: LucideIcons.logOut,
      title: l10n.signedOutTitle,
      detail: l10n.signOutMessage,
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
    // The real deletion: the server transfers the group admin first, deletes
    // the account and signs the session out, so the app returns to Login on
    // its own. The row is dead until that answer; a failure is one sentence.
    setState(() => _deletingAccount = true);
    try {
      await ref.read(profileControllerProvider.notifier).deleteAccount();
    } on Object {
      if (!mounted) return;
      setState(() => _deletingAccount = false);
      KhatwaToast.show(
        context,
        title: l10n.profileDeleteFailed,
        type: ToastType.error,
        icon: LucideIcons.trash2,
      );
      return;
    }
    if (!mounted) return;
    setState(() => _deletingAccount = false);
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
/// chip — the HTML `.prof-slim`. The avatar now shows the real photo
/// when there is one, filling its circle edge to edge (no ring, no
/// margin), with a camera badge that opens the photo picker.
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.name,
    required this.email,
    required this.streak,
    required this.streakLabel,
    required this.uploading,
    required this.onTap,
    required this.onAvatarTap,
    this.avatarUrl,
  });

  final String name;
  final String email;
  final int streak;
  final String streakLabel;

  /// True while an avatar upload is running.
  final bool uploading;

  /// Tapping the card edits the name.
  final VoidCallback onTap;

  /// Tapping the avatar (or its badge) picks a new photo.
  final VoidCallback onAvatarTap;

  /// The stored avatar URL, or the Google one, or null.
  final String? avatarUrl;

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
              _ProfileAvatar(
                name: name,
                imageUrl: avatarUrl,
                uploading: uploading,
                onTap: onAvatarTap,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: Text(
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
                        ),
                        const SizedBox(width: 6),
                        // A pencil next to the name, so it is obvious the
                        // card is tappable and the name can be edited.
                        Icon(LucideIcons.pencil, size: 14, color: muted),
                      ],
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

/// The profile avatar: the user's photo (or their initial), with a
/// camera badge that invites tapping to change it. While an upload
/// runs, a translucent scrim and a small spinner cover the picture
/// and taps are ignored.
class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({
    required this.name,
    required this.uploading,
    required this.onTap,
    this.imageUrl,
  });

  /// Display name (its first letter is the fallback).
  final String name;

  /// True while an avatar upload is running.
  final bool uploading;

  /// Opens the photo picker.
  final VoidCallback onTap;

  /// Stored or Google avatar URL, if any.
  final String? imageUrl;

  /// Opens the picker, unless an upload is already running — then the
  /// tap is swallowed so it never reaches the card behind.
  void _handleTap() {
    if (uploading) return;
    onTap();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final emerald = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return GestureDetector(
      onTap: _handleTap,
      behavior: HitTestBehavior.opaque,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          KhatwaAvatar(
            name: name,
            backgroundColor: emerald,
            size: 68,
            imageUrl: imageUrl,
            // The bright dark-mode emerald needs a dark letter, exactly like
            // the letter avatar it replaces.
            foregroundColor: isDark ? const Color(0xFF07332B) : Colors.white,
          ),
          if (uploading) const Positioned.fill(child: _AvatarUploadScrim()),
          // The camera badge, bottom-trailing (end) corner.
          PositionedDirectional(
            end: -2,
            bottom: -2,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: emerald,
                border: Border.all(color: card, width: 2),
              ),
              alignment: Alignment.center,
              child: const Icon(
                LucideIcons.camera,
                size: 13,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Translucent circular scrim with a spinner, shown over the avatar
/// while its new photo uploads.
class _AvatarUploadScrim extends StatelessWidget {
  const _AvatarUploadScrim();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        color: Color(0x66000000),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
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
    this.khatmahs,
  });

  /// Null means **not measured yet**: the cell shows a dash, never a 0 that
  /// nothing read.
  final int? pages;
  final int? points;
  final int? freezes;

  /// Finished khatmahs — an achievement, never points.
  final int? khatmahs;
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
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final line = isDark ? KhatwaColors.darkLine : KhatwaColors.lightLine;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    String show(int? value) => value == null ? '—' : '$value';
    final cells = <({String value, String label})>[
      (value: show(widget.pages), label: widget.pagesLabel),
      (value: show(widget.points), label: widget.pointsLabel),
      (value: show(widget.freezes), label: widget.freezesLabel),
      (value: show(widget.khatmahs), label: l10n.completedKhatmahsLabel),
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
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            height: 1.3,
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

/// The stats card's placeholder: the same soft card — radius 18, the row's
/// 11/4 padding, four cells split by 1px hairlines — with a value line and a
/// label line where the numbers go, at the heights they occupy.
class _StatsSkeleton extends StatelessWidget {
  const _StatsSkeleton();

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.line),
      ),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < 4; i++) ...<Widget>[
            if (i > 0) Container(width: 1, height: 32, color: t.line),
            const Expanded(
              child: Column(
                children: <Widget>[
                  KhatwaSkeleton.line(width: 28, height: 17),
                  SizedBox(height: 5),
                  KhatwaSkeleton.line(width: 46, height: 10),
                ],
              ),
            ),
          ],
        ],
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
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

/// Appearance card: the day/night row and the reduce-effects row,
/// separated by a full-bleed divider and each carrying its own
/// padding — the same structure as [_RowsCard]. The HTML
/// `.appearance` supplies the radius-18 look.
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
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
                            mode == ThemeMode.dark
                                ? l10n.nightMode
                                : l10n.dayMode,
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
          ),
          Divider(height: 1, color: line),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: _ReduceEffectsRow(),
          ),
        ],
      ),
    );
  }
}

/// Reduce-effects row inside the appearance card: a title and
/// subtitle with a [Switch] that turns the soft backdrop blur off
/// for slower devices. Watches [blurEffectsProvider] directly, so
/// only this row rebuilds when the preference changes.
class _ReduceEffectsRow extends ConsumerWidget {
  const _ReduceEffectsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final l10n = AppLocalizations.of(context);
    // The provider tracks whether the blur is DRAWN; the row's switch
    // means "reduce effects", so its value is the inverse.
    final blurOn = ref.watch(blurEffectsProvider);
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.reduceEffects,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: ink,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                l10n.reduceEffectsSub,
                style: TextStyle(
                  fontSize: 12,
                  color: muted,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Switch(
          value: !blurOn,
          onChanged: (value) =>
              unawaited(ref.read(blurEffectsProvider.notifier).set(!value)),
        ),
      ],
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

/// The name-edit card: a centred rounded card in Khatwa's own design language,
/// not the plain Material [AlertDialog].
///
/// It owns the save so the wait happens where the name was typed: the button
/// disables itself and reads «جارٍ الحفظ…» until the server answers, a refusal
/// is one short sentence inside the card (which stays open with the typed name,
/// so nothing the user wrote is lost), and only a saved name closes it.
class _NameEditDialog extends StatefulWidget {
  const _NameEditDialog({required this.initial, required this.onSave});

  /// The name to start from — the loaded profile, never a demo value.
  final String initial;

  /// Saves the typed name; answers the one sentence to show on a refusal, or
  /// null when the server accepted it.
  final Future<String?> Function(String name) onSave;

  @override
  State<_NameEditDialog> createState() => _NameEditDialogState();
}

class _NameEditDialogState extends State<_NameEditDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Typing again clears the last refusal and re-evaluates the save button.
  void _onChanged() => setState(() => _error = null);

  Future<void> _save() async {
    if (_saving) return;
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(name);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final card = isDark ? KhatwaColors.darkCard : KhatwaColors.lightCard;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final soft = isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft;
    final accent = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    final onAccent = isDark ? const Color(0xFF07332B) : Colors.white;
    final canSave = !_saving && _controller.text.trim().isNotEmpty;
    return Material(
      type: MaterialType.transparency,
      child: Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 22),
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(26),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x6105140F),
                blurRadius: 70,
                offset: Offset(0, 30),
              ),
            ],
          ),
          child: KhatwaDialogBody(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  l10n.edit,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  autofocus: true,
                  enabled: !_saving,
                  textAlign: TextAlign.center,
                  cursorColor: accent,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => unawaited(_save()),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: ink,
                    fontFamily: AppTheme.fontFamily,
                  ),
                  decoration: InputDecoration(
                    hintText: l10n.displayName,
                    hintStyle: TextStyle(
                      color: muted,
                      fontFamily: AppTheme.fontFamily,
                    ),
                    filled: true,
                    fillColor: soft,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: BorderSide(color: accent, width: 1.5),
                    ),
                  ),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.7,
                      color: KhatwaColors.danger,
                      fontFamily: AppTheme.fontFamily,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: SizedBox(
                        height: 54,
                        child: TextButton(
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(context).pop(),
                          style: TextButton.styleFrom(
                            backgroundColor: soft,
                            foregroundColor: ink,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                          child: Text(l10n.cancel),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: SizedBox(
                        height: 54,
                        child: ElevatedButton(
                          onPressed: canSave ? () => unawaited(_save()) : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: onAccent,
                            disabledBackgroundColor: accent.withValues(
                              alpha: 0.6,
                            ),
                            disabledForegroundColor: onAccent,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                          child: _saving
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    KhatwaSpinner(size: 16, color: onAccent),
                                    const SizedBox(width: 8),
                                    Text(l10n.saving),
                                  ],
                                )
                              : Text(l10n.save),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings → القراءة → اتجاه التمرير.
///
/// Three options, each with its own icon and a one-line description, so what
/// each one does is obvious before it is chosen. The choice is device-local,
/// applies to the one reader everywhere, and takes effect the next time the
/// reader opens — there is no direction control inside the reader itself.
class _ReadingDirectionRow extends ConsumerWidget {
  const _ReadingDirectionRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final direction = ref.watch(readingDirectionControllerProvider);
    return _SettingsRow(
      icon: direction.icon,
      tile: _TileTone.blue,
      title: l10n.scrollDirection,
      subtitle: _directionHint(l10n, direction),
      onTap: () => unawaited(_pick(context, ref, direction)),
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    ReadingDirection current,
  ) async {
    // The notifier is taken *before* the sheet is shown. Using `ref` after the
    // await is what silently dropped the choice: this row can be rebuilt (or
    // its screen unmounted) while the sheet is up, and a stale `WidgetRef`
    // throws — so the write never happened and the setting looked like it
    // "reset" every time.
    final controller = ref.read(readingDirectionControllerProvider.notifier);
    final chosen = await showKhatwaModalBottomSheet<ReadingDirection>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ReadingDirectionSheet(current: current),
    );
    if (chosen == null) return;
    await controller.set(chosen);
  }
}

/// The three directions, with the current one marked.
class _ReadingDirectionSheet extends StatelessWidget {
  const _ReadingDirectionSheet({required this.current});

  final ReadingDirection current;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? KhatwaColors.darkInk : KhatwaColors.lightInk;
    final muted = isDark ? KhatwaColors.darkMuted : KhatwaColors.lightMuted;
    final emerald = isDark ? KhatwaColors.emeraldDark : KhatwaColors.emerald;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l10n.scrollDirection,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: ink,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.scrollDirectionSub,
              style: TextStyle(
                fontSize: 12.5,
                color: muted,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
            const SizedBox(height: 12),
            for (final direction in ReadingDirection.values)
              InkWell(
                onTap: () => Navigator.of(context).pop(direction),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 12,
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(direction.icon, size: 20, color: emerald),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _directionLabel(l10n, direction),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: ink,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _directionHint(l10n, direction),
                              style: TextStyle(
                                fontSize: 12,
                                color: muted,
                                fontFamily: AppTheme.fontFamily,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (direction == current)
                        Icon(LucideIcons.check, size: 18, color: emerald),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Settings → القراءة → what of the mushaf is already on this device.
///
/// Deliberately quiet and read-only. A setting is the one place download state
/// may be shown; everywhere else it stays out of the way — no banner, no
/// prompt, no barrier, and no talk about the connection.
class _MushafStorageRow extends ConsumerWidget {
  const _MushafStorageRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(mushafRevisionProvider);
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final stats = ref.watch(mushafDownloaderProvider).stats;
    // One line and a slim bar: the three stacked lines this used to show were
    // taller than the row and were being clipped. It reports, it never opens.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: <Widget>[
          Icon(LucideIcons.cloudDownload, size: 20, color: tokens.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.mushafDownloaded(stats.cachedPages, kMushafPageCount),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KhatwaText.rowTitle(tokens.ink),
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: (stats.cachedPages / kMushafPageCount).clamp(0, 1),
                    minHeight: 4,
                    backgroundColor: tokens.line,
                    color: tokens.pri,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(stats.readableSize, style: KhatwaText.rowSub(tokens.muted)),
        ],
      ),
    );
  }
}

String _directionLabel(AppLocalizations l10n, ReadingDirection direction) =>
    switch (direction) {
      ReadingDirection.down => l10n.scrollDown,
      ReadingDirection.right => l10n.scrollRight,
      ReadingDirection.left => l10n.scrollLeft,
    };

String _directionHint(AppLocalizations l10n, ReadingDirection direction) =>
    switch (direction) {
      ReadingDirection.down => l10n.scrollDownHint,
      ReadingDirection.right => l10n.scrollRightHint,
      ReadingDirection.left => l10n.scrollLeftHint,
    };
