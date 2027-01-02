import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:khatwa/features/mushaf/presentation/downloads_screen.dart';
import 'package:khatwa/features/updates/application/check_everything.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/presentation/ota_diagnostics_card.dart';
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
import 'package:khatwa/logic/providers/referral_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/logic/providers/verification_badge_provider.dart';
import 'package:khatwa/ui/screens/about/about_screen.dart';
import 'package:khatwa/ui/screens/app_admin/admin_dashboard_screen.dart';
import 'package:khatwa/ui/screens/group/group_screen.dart';
import 'package:khatwa/ui/screens/notifications/notification_prefs_card.dart';
import 'package:khatwa/ui/screens/statistics/statistics_screen.dart';
import 'package:khatwa/ui/widgets/design/khatwa_celebration.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/verification_badge.dart';
import 'package:khatwa/ui/widgets/image_cropper.dart';
import 'package:khatwa/ui/widgets/invite_gift_button.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/profile_stats_section.dart';
import 'package:khatwa/ui/widgets/redeem_invite_dialog.dart';
import 'package:khatwa/ui/widgets/referral_share.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

// The whole card is real now: the name and photo from
// `profileControllerProvider` (and Google's meanwhile), the totals from the
// ledger (`my_totals`), the freeze count from `my_freeze`, and the streak from
// the shown group's day view — a personal streak is per group (PRD §5).

// Settings subtitle, WITHOUT the privacy mention: the Privacy
// screen was deleted entirely (user decision 2026-12-09), so the
// subtitle must not promise it.

/// Profile / Settings — faithful rebuild of the HTML prototype's
/// `#view-settings`, calmer and uncluttered.
///
/// Layout (HTML v17): subhead with back button + title/subtitle + the gold
/// **invitation** gift (redeem a code; a checkmark once redeemed); compact
/// one-line profile (avatar letter, name, email, streak chip); the points card
/// **with «إحصائياتي» directly beneath it** (owner, 2026-12-13); then the
/// labelled card groups — المظهر (sun/moon switch, reduce effects, the
/// visual-glitch fix), القراءة, التنبيهات, التطبيق (updates, about, share),
/// الحساب (sign out, delete account). There is no «نشاطي» heading: the
/// statistics button belongs to the numbers, not to a section of the settings
/// list, and there is no invitation card: the gift in the header replaced it
/// (owner, 2026-12-13).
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

  /// True while «مشاركة التطبيق» is fetching the member's own code and opening
  /// the share sheet. The row goes dead and spins, so a second tap cannot open
  /// two sheets.
  bool _sharing = false;

  /// Pull-to-refresh: the profile card, the streak, the points and the group
  /// are re-read; nothing on this screen is painted stale.
  Future<void> _refresh() async {
    final l10n = AppLocalizations.of(context);
    ref
      ..invalidate(profileControllerProvider)
      ..invalidate(myTotalsProvider)
      ..invalidate(myFreezeProvider)
      // The invitation facts are the member's own too: the gift's
      // gift-or-checkmark state comes from them, so a pull re-reads it with the
      // rest of the profile.
      ..invalidate(referralStatsProvider);
    final groupId = ref.read(currentGroupProvider).value?.id;
    try {
      await Future.wait<Object?>(<Future<Object?>>[
        ref.read(profileControllerProvider.future),
        ref.read(myTotalsProvider.future),
        ref.read(myFreezeProvider.future),
        ref.read(myGroupsProvider.notifier).reload(),
        ref.read(referralStatsProvider.future),
        if (groupId != null)
          ref.read(groupDayProvider(groupId).notifier).reload(),
      ]);
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.refreshFailed,
        type: ToastType.error,
      );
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
    // The freeze counter — null until that read lands, so the card shows «—»
    // rather than a 0 nobody took. (Pages, points and khatmahs come through the
    // load gate below, which owns their "not measured yet" state.)
    final freeze = ref.watch(myFreezeProvider).value;
    // The personal streak is a **per-group** fact (PRD §5), so the badge shows
    // the streak in the group the app is currently showing; with no group there
    // is no streak, and 0 is the truth rather than a guess.
    final current = ref.watch(currentGroupProvider).value;
    // The invitation facts: the header's gift draws as a checkmark once the
    // member has redeemed a code, and «مشاركة التطبيق» sends their own code.
    // One source for both (owner, 2026-12-13).
    final referral = ref.watch(referralStatsProvider).value;
    final hasRedeemed = referral?.hasRedeemed ?? false;
    final ownerId = account?.id;
    final badgeTiers = ownerId == null
        ? null
        : ref.watch(verificationBadgesProvider).value?[ownerId];
    final isOwner =
        badgeTiers != null && badgeTiers.contains(VerificationBadgeTier.gold);
    var streak = 0;
    var streakFrozen = false;
    if (current != null) {
      final rows = ref.watch(groupDayProvider(current.id)).value ?? const [];
      for (final row in rows) {
        if (row.userId == account?.id) {
          streak = row.personalStreak;
          streakFrozen = row.streakFrozen;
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
                  trailing: InviteGiftButton(
                    redeemed: hasRedeemed,
                    onTap: () => unawaited(_redeemInvite(hasRedeemed)),
                  ),
                ),
                const SizedBox(height: 8),
                _ProfileCard(
                  userId: account?.id ?? profileData?.id,
                  name: name,
                  email: email,
                  avatarUrl: avatarUrl,
                  uploading: _uploading,
                  streak: streak,
                  streakLabel: l10n.daysWord,
                  streakFrozen: streakFrozen,
                  onTap: _editName,
                  onAvatarTap: _pickAvatar,
                ),
                const SizedBox(height: 10),
                // The name, the photo and the streak already draw from the
                // cache on frame 1 (this screen is cache-first by design), so
                // only the ledger-backed numbers need the gate: nothing for
                // 300 ms, then the stat skeleton — never a card full of «—».
                //
                // The block carries «إحصائياتي» directly under the numbers it
                // explains (owner, 2026-12-13): reading a figure and asking for
                // the rest of it are one gesture apart.
                KhatwaLoadGate(
                  value: ref.watch(myTotalsProvider),
                  skeleton: const ProfileStatsSkeleton(),
                  onRetry: () => ref.invalidate(myTotalsProvider),
                  builder: (context, totals) => ProfileStatsSection(
                    pages: totals.pagesRead,
                    points: totals.points,
                    freezes: freeze?.available,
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
                    onOpenStatistics: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => StatisticsScreen(
                          onGroupTap: (group) => Navigator.of(context).push(
                            KhatwaSubRoute<void>(
                              builder: (_) => GroupScreen(group: group),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // The invitation hub used to sit here as a large card. It is a
                // single gold gift in the header now (owner, 2026-12-13):
                // redeeming a code and sharing the app were the only two things
                // the card did, and both are one tap away — the gift opens the
                // redeem modal, and «مشاركة التطبيق» below sends the same
                // invitation message.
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
                    _RecitationDownloadsRow(
                      icon: Lu.download,
                      tile: _TileTone.blue,
                    ),
                  ],
                ),
                // The switches themselves live here, inline, under their own
                // heading: a chevron to a sub-screen made a two-second decision
                // look like a screen of its own. The one row that stays a
                // sub-screen is «تذكيرات الورد» — the per-group time pickers.
                // No hint under it: the switches below say what they do.
                _SectionLabel(label: l10n.notifications),
                const NotificationPrefsCard(),
                // «نشاطي» used to sit here as a section of its own, holding the
                // one row that opens the statistics. The row is gone from this
                // list on purpose: it lives directly under the points card at
                // the top of the screen now (owner, 2026-12-13), where the
                // numbers it explains are.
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
                      trailing: _sharing
                          ? KhatwaSpinner(color: muted, size: 18)
                          : null,
                      // The **same** invitation the invitation system sends:
                      // one message, one constant, carrying this member's own
                      // code (owner, 2026-12-13).
                      onTap: _sharing ? null : _shareApp,
                    ),
                  ],
                ),
                if (isOwner) ...<Widget>[
                  const SizedBox(height: 8),
                  const OtaDiagnosticsCard(),
                ],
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
    // One button, both channels, in the order that keeps them from doubling up
    // on the member: the full release first (it wins), then the fast update.
    // Nothing technical is shown either way — the release channel states its
    // own one sentence and the patch channel is silent (owner, 2026-12-13).
    await checkEverything(
      checkRelease: () =>
          ref.read(updateControllerProvider.notifier).check(force: true),
      releaseAvailable: () => ref.read(updateControllerProvider).hasUpdate,
      checkPatch: () async {
        await ref.read(patchControllerProvider.notifier).checkNow();
      },
    );
  }

  /// The header's gift: redeem a friend's code — or, once one has been
  /// redeemed, say so plainly instead of opening a field that can never work
  /// (a member redeems once, ever; the server refuses the rest).
  Future<void> _redeemInvite(bool hasRedeemed) async {
    if (hasRedeemed) {
      KhatwaToast.show(
        context,
        title: l10n.referralAlreadyRedeemed,
        icon: LucideIcons.badgeCheck,
      );
      return;
    }
    final linked = await showRedeemInviteDialog(context);
    if (!mounted || !linked) return;
    // Both moved on the server: the flag behind the gift, and the points the
    // card above counts.
    ref
      ..invalidate(referralStatsProvider)
      ..invalidate(myTotalsProvider);
  }

  /// «مشاركة التطبيق»: the invitation itself, with the member's own code.
  ///
  /// The message is [AppConstants.referralShareAr] — the one copy in the app —
  /// so what a friend receives from Settings is exactly what the invitation
  /// system sends. The row waits (and spins) for the code instead of sharing a
  /// message with a hole in it.
  Future<void> _shareApp() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    String? code;
    try {
      final stats = await ref.read(referralStatsProvider.future);
      code = stats.hasCode ? stats.code : null;
    } on Object {
      code = null;
    }
    if (!mounted) return;
    if (code == null) {
      setState(() => _sharing = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    try {
      await shareReferralInvite(context, code);
    } on Object {
      // Closing the sheet without picking an app is not a failure.
    }
    if (mounted) setState(() => _sharing = false);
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
    KhatwaCelebration.show(
      context,
      confetti: false,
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
    this.trailing,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;

  /// An action belonging to the screen itself, at the far inline end — the
  /// invitation gift lives here (owner, 2026-12-13).
  final Widget? trailing;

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
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 8),
            trailing!,
          ],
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
    this.streakFrozen = false,
    this.userId,
    this.avatarUrl,
  });

  /// The signed-in member's id, for the verified-owner badge.
  final String? userId;

  final String name;
  final String email;
  final int streak;
  final String streakLabel;
  final bool streakFrozen;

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
                        VerificationBadge(userId: userId, size: 17),
                        const SizedBox(width: 3),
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
                      streakFrozen ? LucideIcons.snowflake : LucideIcons.flame,
                      size: 15,
                      color: streakFrozen
                          ? KhatwaColors.freezeBlue
                          : isDark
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
          margin: const EdgeInsets.symmetric(horizontal: 20),
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
          decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(26),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x6105140F),
                blurRadius: 56,
                offset: Offset(0, 24),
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
                const SizedBox(height: 14),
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
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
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
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              fontFamily: AppTheme.fontFamily,
                            ),
                          ),
                          child: Text(
                            l10n.cancel,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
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
                              fontSize: 15,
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
                                    Flexible(
                                      child: Text(
                                        l10n.saving,
                                        maxLines: 2,
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ],
                                )
                              : Text(
                                  l10n.save,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                ),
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
/// A setting is the one place download state may be shown; everywhere else it
/// stays out of the way — no banner, no prompt, no barrier, and no talk about
/// the connection. It is also a **control**, not a gauge: a tap starts the
/// sweep and answers at once (a toast, and the row's own state), and while it
/// runs it offers «إيقاف مؤقت» — the same two answers the notification gives,
/// because a member who is looking at the app should not have to reach for the
/// shade to stop it (owner, 2026-12-16c).
class _MushafStorageRow extends ConsumerWidget {
  const _MushafStorageRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final downloader = ref.watch(qcfRuntimeProvider).value?.downloader;
    if (downloader == null) return const SizedBox(height: 64);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        downloader.revision,
        downloader.running,
        downloader.paused,
      ]),
      builder: (context, _) {
        final stats = downloader.stats;
        final done = stats.isComplete;
        final running = downloader.running.value;
        final paused = downloader.paused.value;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _start(context, l10n, downloader, done: done),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: <Widget>[
                  if (running || paused)
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: Center(
                        child: KhatwaSpinner(color: tokens.pri, size: 16),
                      ),
                    )
                  else
                    Icon(Lu.cloudDownload, size: 20, color: tokens.muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                l10n.mushafDownloadTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: KhatwaText.rowTitle(tokens.ink),
                              ),
                            ),
                            if (running || paused)
                              IconButton(
                                onPressed: running
                                    ? downloader.pause
                                    : downloader.start,
                                tooltip: running
                                    ? l10n.recitationDownloadPause
                                    : l10n.recitationDownloadResume,
                                iconSize: 18,
                                visualDensity: VisualDensity.compact,
                                color: tokens.pri,
                                icon: Icon(
                                  running
                                      ? LucideIcons.pause
                                      : LucideIcons.play,
                                ),
                              ),
                            Text(
                              paused
                                  ? l10n.recitationDownloadPausedLabel
                                  : done
                                  ? l10n.mushafDownloadComplete
                                  : '${stats.percent}%',
                              style: KhatwaText.rowSub(tokens.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: (stats.percent / 100).clamp(0, 1),
                            minHeight: 4,
                            backgroundColor: tokens.line,
                            color: paused ? tokens.muted : tokens.pri,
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
      },
    );
  }

  /// Answers the tap **at once**: the sweep starts, and one sentence says so.
  /// A member who taps and sees nothing has no way to tell a download that
  /// began from a button that did nothing (owner, 2026-12-16c).
  void _start(
    BuildContext context,
    AppLocalizations l10n,
    QcfDownloader downloader, {
    required bool done,
  }) {
    if (done) {
      KhatwaToast.show(
        context,
        title: l10n.mushafDownloadAlreadyComplete,
        icon: Lu.check,
      );
      return;
    }
    downloader.start();
    KhatwaToast.show(
      context,
      title: l10n.mushafDownloadStarted,
      icon: Lu.cloudDownload,
    );
  }
}

/// Settings → القراءة → «تحميل القراء»: the reciters' own audio, kept on the
/// phone for listening with no connection.
class _RecitationDownloadsRow extends StatelessWidget {
  const _RecitationDownloadsRow({required this.icon, required this.tile});

  final IconData icon;
  final _TileTone tile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _SettingsRow(
      icon: icon,
      tile: tile,
      title: l10n.recitationDownloadsTitle,
      subtitle: l10n.readingDownloadsSubtitle,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const RecitationDownloadsScreen(),
        ),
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
