import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/notification_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:material_ui/material_ui.dart';

/// Simple profile screen: Google name/picture, editable name, sign out and
/// account deletion (PRD §5.2, §5.3). The real design is a later phase.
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
    final hasAvatar = avatarUrl != null && avatarUrl.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: CircleAvatar(
            radius: 48,
            foregroundImage: hasAvatar ? NetworkImage(avatarUrl) : null,
            child: const Icon(Icons.person, size: 48),
          ),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _nameController,
          enabled: !_busy,
          maxLength: AppConstants.maxDisplayNameLength,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: l10n.profileEditName,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => unawaited(_save(l10n)),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : () => unawaited(_save(l10n)),
          child: Text(l10n.profileSave),
        ),
        const SizedBox(height: 24),
        const _NotificationsCard(),
        const SizedBox(height: 32),
        OutlinedButton(
          onPressed: _busy ? null : () => unawaited(_signOut()),
          child: Text(l10n.signOut),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: _busy ? null : () => unawaited(_confirmDelete(l10n)),
          child: Text(
            l10n.profileDeleteAccount,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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

/// Shows whether this device is registered to receive the Phase 1.5
/// notifications, and lets the user try again (PRD §12).
class _NotificationsCard extends ConsumerWidget {
  const _NotificationsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final registration = ref.watch(deviceRegistrationProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.pushNotificationsTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            registration.when(
              loading: () => const LinearProgressIndicator(),
              error: (error, stackTrace) =>
                  Text(l10n.pushNotificationsUnavailable),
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
              onPressed: () => unawaited(
                ref.read(deviceRegistrationProvider.notifier).retry(),
              ),
              icon: const Icon(Icons.notifications_active_outlined),
              label: Text(l10n.pushNotificationsEnable),
            ),
          ],
        ),
      ),
    );
  }
}
