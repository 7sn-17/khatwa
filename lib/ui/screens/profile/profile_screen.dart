import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/config/feature_flags.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/presentation/update_failure_text.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/notification_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/logic/providers/theme_mode_controller.dart';
import 'package:khatwa/ui/widgets/design/day_night_switch.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The account screen, rebuilt from the approved design (`#view-settings`):
/// a compact profile strip, the day/night switch, one-line rows with their
/// value beside them, and a centred dialog for anything that edits data.
///
/// Every value is real: the Google name/email/avatar, the device's
/// notification readiness, the installed version and the live update/OTA
/// state. Rows whose screen is not built yet (statistics, privacy, sharing)
/// are behind [FeatureFlags] so nothing opens an empty page.
class ProfileScreen extends ConsumerStatefulWidget {
  /// Creates a [ProfileScreen].
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final TextEditingController _nameController = TextEditingController();
  String? _syncedName;
  bool _busy = false;
  bool _checkingUpdates = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final profileState = ref.watch(profileControllerProvider);
    final current = profileState.value;

    // Fill the field once the profile arrives (and after a rename).
    if (current != null && current.displayName != _syncedName) {
      _syncedName = current.displayName;
      _nameController.text = current.displayName;
    }

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: profileState.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) =>
              Center(child: Text(l10n.profileLoadFailed)),
          data: (profile) => profile == null
              ? Center(child: Text(l10n.loginWithGoogle))
              : _Body(
                  displayName: profile.displayName,
                  avatarUrl: profile.avatarUrl,
                  checkingUpdates: _checkingUpdates,
                  onBack: _back,
                  onEditName: () => unawaited(_editName(l10n)),
                  onCheckUpdates: () => unawaited(_checkUpdates(l10n)),
                  onShowDiagnostics: () => unawaited(_showDiagnostics(l10n)),
                  onSignOut: _busy ? null : () => unawaited(_signOut()),
                  onDelete: _busy
                      ? null
                      : () => unawaited(_confirmDelete(l10n)),
                  onShowAbout: () => unawaited(_showAbout(l10n)),
                ),
        ),
      ),
    );
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/groups');
    }
  }

  Future<void> _editName(AppLocalizations l10n) async {
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _EditNameDialog(
        controller: _nameController,
        title: l10n.editNameTitle,
        label: l10n.profileEditName,
        save: l10n.profileSave,
        cancel: l10n.commonCancel,
        emptyError: l10n.profileNameEmpty,
        maxLength: AppConstants.maxDisplayNameLength,
      ),
    );
    if (name == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(profileControllerProvider.notifier).rename(name);
      _showMessage(l10n.profileSaved);
    } on Object {
      _showMessage(l10n.profileSaveFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkUpdates(AppLocalizations l10n) async {
    setState(() => _checkingUpdates = true);
    try {
      // The full release first, then the OTA channel — the same pair the
      // updates button on the old card forced, with the same cooldown bypass.
      await ref.read(updateControllerProvider.notifier).check(force: true);
      await ref.read(patchControllerProvider.notifier).checkNow();
      if (!mounted) return;

      final update = ref.read(updateControllerProvider);
      final patch = ref.read(patchControllerProvider);

      // One honest sentence, never the fallback's internals.
      if (patch.failureKind != null) {
        _showMessage(updateFailureText(l10n, patch.failureKind!));
        return;
      }
      if (update.errorKind != null) {
        _showMessage(updateFailureText(l10n, update.errorKind!));
        return;
      }
      // A found release is presented by the app-level UpdateGate; a found
      // patch shows in the progress strip. Only "nothing new" needs a word.
      if (!update.hasUpdate && !patch.busy && !patch.pendingRestart) {
        _showMessage(l10n.updatesUpToDate);
      }
    } on Object {
      _showMessage(updateFailureText(l10n, UpdateFailureKind.unknown));
    } finally {
      if (mounted) setState(() => _checkingUpdates = false);
    }
  }

  Future<void> _showAbout(AppLocalizations l10n) {
    final t = KhatwaTokens.of(context);
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.aboutTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l10n.aboutBody, style: KhatwaText.body(t.muted)),
            SizedBox(height: 18.h),
            Text(l10n.aboutContact, style: KhatwaText.rowTitle(t.ink)),
            SizedBox(height: 10.h),
            Row(
              children: <Widget>[
                _ContactChip(
                  label: l10n.contactWhatsApp,
                  icon: Lu.messageCircle,
                  onTap: () => unawaited(
                    launchUrl(
                      Uri.parse('https://wa.me/963984623461'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                ),
                SizedBox(width: 8.w),
                _ContactChip(
                  label: l10n.contactTelegram,
                  icon: Lu.send,
                  onTap: () => unawaited(
                    launchUrl(
                      Uri.parse('https://t.me/DOVx3'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.commonClose),
          ),
        ],
      ),
    );
  }

  /// The update diagnostics, kept for on-device support. Hidden behind a long
  /// press so the designed screen never shows internal machinery.
  Future<void> _showDiagnostics(AppLocalizations l10n) {
    final t = KhatwaTokens.of(context);
    final patch = ref.read(patchControllerProvider);
    final version = ref.read(installedVersionProvider).value;
    final versionText = version == null
        ? '—'
        : '${version.label} (${version.build})';

    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.otaDiagnosticsTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _DiagnosticRow(label: l10n.otaInstalled, value: versionText),
              _DiagnosticRow(
                label: l10n.otaEngine,
                value: patch.supported
                    ? l10n.otaEngineReady
                    : l10n.otaEngineUnavailable,
              ),
              _DiagnosticRow(
                label: l10n.otaStrategy,
                value: patch.strategy ?? l10n.otaNone,
              ),
              _DiagnosticRow(
                label: l10n.otaSigned,
                value: patch.signed ? l10n.otaSignedYes : l10n.otaSignedNo,
              ),
              _DiagnosticRow(
                label: l10n.otaBootStatus,
                value: patch.bootHealthy == null
                    ? (patch.bootStatus ?? l10n.otaNone)
                    : '${patch.bootStatus} '
                          '(${patch.bootHealthy! ? 'OK' : 'FAILED'})',
              ),
              _DiagnosticRow(
                label: l10n.otaRunningPatch,
                value: patch.runningSeq?.toString() ?? l10n.otaNone,
              ),
              _DiagnosticRow(
                label: l10n.otaAcceptedSeq,
                value: patch.acceptedSeq?.toString() ?? l10n.otaNone,
              ),
              _DiagnosticRow(
                label: l10n.otaLastInstall,
                value: patch.applyResult ?? l10n.otaNone,
              ),
              _DiagnosticRow(
                label: l10n.otaLastCheck,
                value: _time(patch.checkedAt),
              ),
              _DiagnosticRow(
                label: l10n.otaCatalogUrl,
                value: patch.catalogUrl ?? l10n.otaNone,
                small: true,
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.commonClose),
          ),
        ],
      ),
    );
  }

  String _time(DateTime? at) {
    if (at == null) return '—';
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  }

  Future<void> _signOut() async {
    setState(() => _busy = true);
    await ref.read(profileControllerProvider.notifier).signOut();
    if (!mounted) return;
    context.go('/login');
  }

  Future<void> _confirmDelete(AppLocalizations l10n) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.profileDeleteConfirmTitle),
        content: Text(l10n.profileDeleteConfirmBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.commonDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(profileControllerProvider.notifier).deleteAccount();
      if (!mounted) return;
      context.go('/login');
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      _showMessage(l10n.profileDeleteFailed);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// The screen body, split out so it rebuilds from plain values.
class _Body extends ConsumerWidget {
  const _Body({
    required this.displayName,
    required this.avatarUrl,
    required this.checkingUpdates,
    required this.onBack,
    required this.onEditName,
    required this.onCheckUpdates,
    required this.onShowDiagnostics,
    required this.onSignOut,
    required this.onDelete,
    required this.onShowAbout,
  });

  final String displayName;
  final String? avatarUrl;
  final bool checkingUpdates;
  final VoidCallback onBack;
  final VoidCallback onEditName;
  final VoidCallback onCheckUpdates;
  final VoidCallback onShowDiagnostics;
  final VoidCallback? onSignOut;
  final VoidCallback? onDelete;
  final VoidCallback onShowAbout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final t = KhatwaTokens.of(context);
    final account = ref.watch(accountUserProvider);
    final registration = ref.watch(deviceRegistrationProvider);
    final update = ref.watch(updateControllerProvider);
    final patch = ref.watch(patchControllerProvider);
    final version = ref.watch(installedVersionProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final email = account?.email;
    final versionText = version.maybeWhen(
      data: (value) => value.label,
      orElse: () => '—',
    );
    final registered = registration.maybeWhen(
      data: (id) => id != null && id.isNotEmpty,
      orElse: () => false,
    );
    final hasNew = update.hasUpdate || patch.pendingRestart;

    return ListView(
      padding: EdgeInsetsDirectional.only(
        top: KhatwaSpace.pageTop.h,
        start: KhatwaSpace.page.w,
        end: KhatwaSpace.page.w,
        bottom: KhatwaSpace.subBottom.h,
      ),
      children: <Widget>[
        _SubHead(
          title: l10n.settingsTitle,
          subtitle: l10n.settingsSubtitle,
          backLabel: l10n.settingsBack,
          onBack: onBack,
        ),
        SizedBox(height: 8.h),
        _ProfileStrip(
          name: displayName,
          email: email,
          avatarUrl: avatarUrl,
          onTap: onEditName,
        ),
        SetLabel(l10n.setAppearance),
        RowsCard(
          children: <Widget>[
            _AppearanceRow(
              title: l10n.appearanceTitle,
              stateLabel: isDark ? l10n.appearanceDark : l10n.appearanceLight,
              isDark: isDark,
              semanticLabel: l10n.appearanceSwitchLabel,
              onChanged: (_) => unawaited(
                ref
                    .read(themeModeControllerProvider.notifier)
                    .toggle(Theme.of(context).brightness),
              ),
            ),
          ],
        ),
        if (FeatureFlags.statistics || FeatureFlags.privacy) ...<Widget>[
          SetLabel(l10n.setActivity),
          RowsCard(
            children: <Widget>[
              if (FeatureFlags.statistics)
                SettingRow(
                  icon: Lu.trendingUp,
                  tone: TileTone.gold,
                  title: l10n.statsTitle,
                  subtitle: l10n.statsSubtitle,
                  showChevron: true,
                  onTap: () {},
                ),
              if (FeatureFlags.privacy)
                SettingRow(
                  icon: Lu.shield,
                  tone: TileTone.blue,
                  title: l10n.privacyTitle,
                  subtitle: l10n.privacySubtitle,
                  showChevron: true,
                  onTap: () {},
                ),
            ],
          ),
        ],
        SetLabel(l10n.setNotifications),
        RowsCard(
          children: <Widget>[
            SettingRow(
              icon: Lu.bell,
              tone: TileTone.rose,
              title: l10n.notifRowTitle,
              subtitle: l10n.notifRowSubtitle,
              trailing: Switch(
                value: registered,
                onChanged: (_) => unawaited(
                  ref.read(deviceRegistrationProvider.notifier).retry(),
                ),
              ),
            ),
          ],
        ),
        SetLabel(l10n.setApp),
        RowsCard(
          children: <Widget>[
            _UpdatesRow(
              title: l10n.updatesRowTitle,
              subtitle: l10n.updatesRowSubtitle,
              version: versionText,
              badge: l10n.updatesBadgeNew,
              showBadge: hasNew,
              checking: checkingUpdates,
              onTap: onCheckUpdates,
              onLongPress: onShowDiagnostics,
            ),
            SettingRow(
              icon: Lu.info,
              title: l10n.aboutTitle,
              subtitle: l10n.aboutSubtitle,
              showChevron: true,
              onTap: onShowAbout,
            ),
            if (FeatureFlags.shareApp)
              SettingRow(
                icon: Lu.share2,
                title: l10n.shareTitle,
                subtitle: l10n.shareSubtitle,
                onTap: () {},
              ),
          ],
        ),
        SetLabel(l10n.setAccount),
        RowsCard(
          children: <Widget>[
            SettingRow(icon: Lu.logOut, title: l10n.signOut, onTap: onSignOut),
            SettingRow(
              icon: Lu.trash2,
              title: l10n.profileDeleteAccount,
              subtitle: l10n.deleteAccountSubtitle,
              danger: true,
              onTap: onDelete,
            ),
          ],
        ),
        SizedBox(height: 24.h),
      ],
    );
  }
}

/// The sub-screen header: round back button, title and one calm subtitle.
class _SubHead extends StatelessWidget {
  const _SubHead({
    required this.title,
    required this.subtitle,
    required this.backLabel,
    required this.onBack,
  });

  final String title;
  final String subtitle;
  final String backLabel;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Row(
        children: <Widget>[
          Semantics(
            button: true,
            label: backLabel,
            child: InkWell(
              onTap: onBack,
              customBorder: const CircleBorder(),
              child: Container(
                width: 44.w,
                height: 44.w,
                decoration: BoxDecoration(
                  color: t.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: t.line),
                ),
                child: Icon(Lu.chevronRight, size: 20.w, color: t.ink),
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(title, style: KhatwaText.screenTitle(t.ink)),
                SizedBox(height: 1.h),
                Text(subtitle, style: KhatwaText.screenSub(t.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The compact profile line (`.prof-slim`): avatar, name, email.
class _ProfileStrip extends StatelessWidget {
  const _ProfileStrip({
    required this.name,
    required this.email,
    required this.avatarUrl,
    required this.onTap,
  });

  final String name;
  final String? email;
  final String? avatarUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final hasAvatar = avatarUrl != null && avatarUrl!.isNotEmpty;
    return Material(
      color: t.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KhatwaRadii.panel.r),
        side: BorderSide(color: t.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KhatwaRadii.panel.r),
        splashColor: Colors.transparent,
        highlightColor: t.card2.withValues(alpha: 0.6),
        child: Padding(
          padding: EdgeInsets.all(KhatwaSpace.card.w),
          child: Row(
            children: <Widget>[
              Container(
                width: 54.w,
                height: 54.w,
                padding: EdgeInsets.all(2.w),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: t.gold2, width: 2),
                ),
                child: CircleAvatar(
                  backgroundColor: t.soft,
                  foregroundImage: hasAvatar ? NetworkImage(avatarUrl!) : null,
                  child: Text(
                    name.isEmpty ? '؟' : String.fromCharCode(name.runes.first),
                    style: TextStyle(
                      fontSize: 20.sp,
                      fontWeight: FontWeight.w700,
                      color: t.pri,
                    ),
                  ),
                ),
              ),
              SizedBox(width: KhatwaSpace.row.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KhatwaText.profileName(t.ink),
                    ),
                    if (email != null && email!.isNotEmpty) ...<Widget>[
                      SizedBox(height: 1.h),
                      Text(
                        email!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.profileMail(t.muted),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              Icon(Lu.pencil, size: 17.w, color: t.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The appearance card: label plus the designed day/night switch.
class _AppearanceRow extends StatelessWidget {
  const _AppearanceRow({
    required this.title,
    required this.stateLabel,
    required this.isDark,
    required this.semanticLabel,
    required this.onChanged,
  });

  final String title;
  final String stateLabel;
  final bool isDark;
  final String semanticLabel;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(title, style: KhatwaText.appearanceTitle(t.ink)),
                SizedBox(height: 2.h),
                Text(stateLabel, style: KhatwaText.appearanceSub(t.muted)),
              ],
            ),
          ),
          DayNightSwitch(
            isDark: isDark,
            onChanged: onChanged,
            semanticLabel: semanticLabel,
          ),
        ],
      ),
    );
  }
}

/// The update row: installed version, a "new" badge, and an in-place spinner
/// while it checks (the design hides the value/badge/chevron meanwhile).
class _UpdatesRow extends StatelessWidget {
  const _UpdatesRow({
    required this.title,
    required this.subtitle,
    required this.version,
    required this.badge,
    required this.showBadge,
    required this.checking,
    required this.onTap,
    required this.onLongPress,
  });

  final String title;
  final String subtitle;
  final String version;
  final String badge;
  final bool showBadge;
  final bool checking;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return SettingRow(
      icon: Lu.refreshCw,
      tone: TileTone.gold,
      title: title,
      subtitle: subtitle,
      onTap: checking ? null : onTap,
      onLongPress: onLongPress,
      trailing: checking
          ? SizedBox(
              width: 18.w,
              height: 18.w,
              child: const CircularProgressIndicator(strokeWidth: 2),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (showBadge) ...<Widget>[
                  NewBadge(badge),
                  SizedBox(width: 6.w),
                ],
                ValuePill(version),
                SizedBox(width: 6.w),
                Icon(Lu.chevronLeft, size: 17.w, color: t.muted),
              ],
            ),
    );
  }
}

/// A designed rename dialog: one field, one save, one cancel.
class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog({
    required this.controller,
    required this.title,
    required this.label,
    required this.save,
    required this.cancel,
    required this.emptyError,
    required this.maxLength,
  });

  final TextEditingController controller;
  final String title;
  final String label;
  final String save;
  final String cancel;
  final String emptyError;
  final int maxLength;

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  bool _invalid = false;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            controller: widget.controller,
            autofocus: true,
            maxLength: widget.maxLength,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: widget.label,
              errorText: _invalid ? widget.emptyError : null,
              prefixIcon: Icon(Lu.pencil, size: 18.w, color: t.muted),
            ),
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancel),
        ),
        FilledButton(onPressed: _save, child: Text(widget.save)),
      ],
    );
  }

  void _save() {
    final value = widget.controller.text.trim();
    if (value.isEmpty) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(value);
  }
}

/// One `label: value` line in the hidden diagnostics dialog.
class _DiagnosticRow extends StatelessWidget {
  const _DiagnosticRow({
    required this.label,
    required this.value,
    this.small = false,
  });

  final String label;
  final String value;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 3.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 118.w,
            child: Text(label, style: KhatwaText.meta(t.muted)),
          ),
          Expanded(
            child: Text(
              value,
              style: small
                  ? KhatwaText.meta(t.muted)
                  : KhatwaText.rowSub(t.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// A small outlined contact chip in the About dialog.
class _ContactChip extends StatelessWidget {
  const _ContactChip({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 16.w),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, 42.h),
        padding: EdgeInsets.symmetric(horizontal: 14.w),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KhatwaRadii.chip.r),
        ),
      ),
    );
  }
}
