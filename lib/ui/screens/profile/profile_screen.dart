import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/notification_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:material_ui/material_ui.dart';

/// The profile: Google name/picture, editable name, notifications, sign out and
/// account deletion (PRD §5.2, §5.3). Warm and simple; the real design is a
/// later phase.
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

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final profileState = ref.watch(profileControllerProvider);
    final current = profileState.value;

    // Fill the field once the profile arrives (and after a rename).
    if (current != null && current.displayName != _syncedName) {
      _syncedName = current.displayName;
      _nameController.text = current.displayName;
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileTitle)),
      body: profileState.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) =>
            Center(child: Text(l10n.profileLoadFailed)),
        data: (profile) => profile == null
            ? Center(child: Text(l10n.loginWithGoogle))
            : _buildBody(
                context,
                l10n,
                displayName: profile.displayName,
                avatarUrl: profile.avatarUrl,
              ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n, {
    required String displayName,
    required String? avatarUrl,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;

    return ListView(
      padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 32.h),
      children: [
        SizedBox(height: 8.h),
        Center(
          child: Container(
            padding: EdgeInsets.all(3.r),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [scheme.tertiary, scheme.primary],
              ),
            ),
            child: CircleAvatar(
              radius: 44.r,
              backgroundColor: scheme.surfaceContainerHighest,
              foregroundImage: hasAvatar ? NetworkImage(avatarUrl) : null,
              child: Icon(
                Icons.person,
                size: 44.r,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        SizedBox(height: 14.h),
        Text(
          displayName,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        SizedBox(height: 24.h),
        _SectionCard(
          children: [
            TextField(
              controller: _nameController,
              enabled: !_busy,
              maxLength: AppConstants.maxDisplayNameLength,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: l10n.profileEditName,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.badge_outlined),
              ),
              onSubmitted: (_) => unawaited(_save(l10n)),
            ),
            SizedBox(height: 12.h),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : () => unawaited(_save(l10n)),
                child: Text(l10n.profileSave),
              ),
            ),
          ],
        ),
        SizedBox(height: 16.h),
        const _NotificationsCard(),
        SizedBox(height: 32.h),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : () => unawaited(_signOut()),
            icon: const Icon(Icons.logout),
            label: Text(l10n.signOut),
          ),
        ),
        SizedBox(height: 6.h),
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            onPressed: _busy ? null : () => unawaited(_confirmDelete(l10n)),
            icon: Icon(Icons.delete_outline, color: scheme.error),
            label: Text(
              l10n.profileDeleteAccount,
              style: TextStyle(color: scheme.error),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _save(AppLocalizations l10n) async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showMessage(l10n.profileNameEmpty);
      return;
    }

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
        actions: [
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

/// A soft, bordered card in the warm theme, shared by the profile sections.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: EdgeInsets.all(16.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

/// Shows whether this device is registered to receive the Phase 1.5
/// notifications, and lets the user try again (PRD §12).
class _NotificationsCard extends ConsumerWidget {
  const _NotificationsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final registration = ref.watch(deviceRegistrationProvider);

    return _SectionCard(
      children: [
        Text(l10n.pushNotificationsTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        registration.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, stackTrace) => Text(l10n.pushNotificationsUnavailable),
          data: (id) => Text(
            (id == null || id.isEmpty)
                ? l10n.pushNotificationsUnavailable
                : l10n.pushNotificationsReady,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () =>
              unawaited(ref.read(deviceRegistrationProvider.notifier).retry()),
          icon: const Icon(Icons.notifications_active_outlined),
          label: Text(l10n.pushNotificationsEnable),
        ),
      ],
    );
  }
}
