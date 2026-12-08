import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/config/feature_flags.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/ui/screens/groups/group_messages.dart';
import 'package:khatwa/ui/widgets/feature_action.dart';
import 'package:material_ui/material_ui.dart';

/// A single group: invite code, members, and the admin actions (PRD §6).
/// Deliberately plain; the real design is a later phase.
class GroupScreen extends ConsumerWidget {
  /// Creates a [GroupScreen] for [groupId].
  const GroupScreen({super.key, required this.groupId});

  /// The group to show.
  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final groupState = ref.watch(groupProvider(groupId));
    final dayState = ref.watch(groupDayProvider(groupId));
    final myId = ref.watch(accountUserProvider)?.id;

    return Scaffold(
      appBar: AppBar(
        title: Text(groupState.value?.name ?? l10n.groupsTitle),
        actions: [
          // Reserved slots for Phase 4: hidden until the feature lands, so the
          // screen never has to be rebuilt around them.
          FeatureAction(
            enabled: FeatureFlags.ranking,
            icon: Icons.leaderboard_outlined,
            label: l10n.featureRanking,
          ),
          FeatureAction(
            enabled: FeatureFlags.bidding,
            icon: Icons.gavel_outlined,
            label: l10n.featureBidding,
          ),
          FeatureAction(
            enabled: FeatureFlags.keepItUp,
            icon: Icons.campaign_outlined,
            label: l10n.featureKeepItUp,
          ),
        ],
      ),
      body: groupState.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(child: Text(l10n.errorGeneric)),
        data: (group) {
          if (group == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.groupUnavailable, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => context.go('/groups'),
                      child: Text(l10n.groupsTitle),
                    ),
                  ],
                ),
              ),
            );
          }
          final isAdmin = myId != null && group.adminId == myId;
          return RefreshIndicator(
            onRefresh: () {
              ref
                ..invalidate(groupProvider(groupId))
                ..invalidate(groupDayProvider(groupId));
              return Future<void>.value();
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Text(
                          l10n.groupInviteCode,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          group.inviteCode,
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(letterSpacing: 4),
                        ),
                        if (isAdmin)
                          InkWell(
                            onTap: () => unawaited(
                              _changePages(context, ref, group.pagesPerDay),
                            ),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    l10n.groupPagesPerDay(group.pagesPerDay),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.edit,
                                    size: 16,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          Text(l10n.groupPagesPerDay(group.pagesPerDay)),
                        if (isAdmin)
                          TextButton.icon(
                            onPressed: () =>
                                unawaited(_regenerate(context, ref)),
                            icon: const Icon(Icons.refresh),
                            label: Text(l10n.groupRegenerate),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => context.push('/groups/$groupId/wird'),
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text(l10n.wirdOpen),
                ),
                const SizedBox(height: 24),
                Text(
                  l10n.groupMembersTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                dayState.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (error, stackTrace) => Text(l10n.errorGeneric),
                  data: (members) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Card(
                        elevation: 0,
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerLow,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.local_fire_department,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    l10n.groupStreakDays(
                                      members.isEmpty
                                          ? 0
                                          : members.first.groupStreak,
                                    ),
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ],
                              ),
                              if (members.isNotEmpty &&
                                  members.first.groupFrozeOn != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  l10n.groupStreakFrozenOn(
                                    _formatDate(members.first.groupFrozeOn!),
                                  ),
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final member in members)
                        ListTile(
                          leading: CircleAvatar(
                            foregroundImage:
                                (member.avatarUrl != null &&
                                    member.avatarUrl!.isNotEmpty)
                                ? NetworkImage(member.avatarUrl!)
                                : null,
                            child: const Icon(Icons.person),
                          ),
                          title: Text(member.displayName),
                          subtitle: Text(
                            _memberSubtitle(
                              l10n,
                              member.isAdmin,
                              member.personalStreak,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _DayStatus(status: member.status),
                              if (isAdmin && !member.isAdmin)
                                IconButton(
                                  icon: const Icon(Icons.admin_panel_settings),
                                  tooltip: l10n.groupMakeAdmin,
                                  onPressed: () => unawaited(
                                    _transfer(
                                      context,
                                      ref,
                                      member.userId,
                                      member.displayName,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: () => unawaited(_leave(context, ref)),
                  icon: const Icon(Icons.logout),
                  label: Text(l10n.groupLeave),
                ),
                if (isAdmin) ...[
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () => unawaited(_end(context, ref)),
                    icon: Icon(
                      Icons.stop_circle,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    label: Text(
                      l10n.groupEnd,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => unawaited(_delete(context, ref)),
                    icon: Icon(
                      Icons.delete_forever,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    label: Text(
                      l10n.groupDelete,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _regenerate(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    try {
      await ref.read(myGroupsProvider.notifier).regenerate(groupId);
      if (context.mounted) _show(context, l10n.groupCodeRegenerated);
    } on GroupException catch (error) {
      if (context.mounted) _show(context, groupErrorText(l10n, error.error));
    } on Object {
      if (context.mounted) _show(context, l10n.errorGeneric);
    }
  }

  Future<void> _changePages(
    BuildContext context,
    WidgetRef ref,
    int current,
  ) async {
    final l10n = AppLocalizations.of(context);
    final pages = await showDialog<int>(
      context: context,
      builder: (context) => _ChangePagesDialog(initial: current),
    );
    if (pages == null || pages == current || !context.mounted) return;
    try {
      await ref.read(myGroupsProvider.notifier).changePages(groupId, pages);
      if (context.mounted) _show(context, l10n.groupPagesUpdated);
    } on GroupException catch (error) {
      if (context.mounted) _show(context, groupErrorText(l10n, error.error));
    } on Object {
      if (context.mounted) _show(context, l10n.errorGeneric);
    }
  }

  Future<void> _transfer(
    BuildContext context,
    WidgetRef ref,
    String userId,
    String name,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _confirm(
      context,
      title: l10n.groupMakeAdmin,
      body: l10n.groupMakeAdminConfirm(name),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(myGroupsProvider.notifier).transferAdmin(groupId, userId);
      if (context.mounted) _show(context, l10n.groupRoleAdmin);
    } on GroupException catch (error) {
      if (context.mounted) _show(context, groupErrorText(l10n, error.error));
    } on Object {
      if (context.mounted) _show(context, l10n.errorGeneric);
    }
  }

  Future<void> _leave(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _confirm(
      context,
      title: l10n.groupLeave,
      body: l10n.groupLeaveConfirm,
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(myGroupsProvider.notifier).leave(groupId);
      if (!context.mounted) return;
      _show(context, l10n.groupLeft);
      context.go('/groups');
    } on GroupException catch (error) {
      if (context.mounted) _show(context, groupErrorText(l10n, error.error));
    } on Object {
      if (context.mounted) _show(context, l10n.errorGeneric);
    }
  }

  Future<void> _end(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _confirm(
      context,
      title: l10n.groupEnd,
      body: l10n.groupEndConfirm,
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(myGroupsProvider.notifier).end(groupId);
      if (!context.mounted) return;
      _show(context, l10n.groupEnded);
      context.go('/groups');
    } on GroupException catch (error) {
      if (context.mounted) _show(context, groupErrorText(l10n, error.error));
    } on Object {
      if (context.mounted) _show(context, l10n.errorGeneric);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _confirm(
      context,
      title: l10n.groupDelete,
      body: l10n.groupDeleteConfirm,
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(myGroupsProvider.notifier).delete(groupId);
      if (!context.mounted) return;
      _show(context, l10n.groupDeleted);
      context.go('/groups');
    } on GroupException catch (error) {
      if (context.mounted) _show(context, groupErrorText(l10n, error.error));
    } on Object {
      if (context.mounted) _show(context, l10n.errorGeneric);
    }
  }

  Future<bool?> _confirm(
    BuildContext context, {
    required String title,
    required String body,
  }) {
    final l10n = AppLocalizations.of(context);
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.commonConfirm),
          ),
        ],
      ),
    );
  }

  void _show(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Lets the admin pick a new daily page count; it applies from tomorrow
/// (PRD §7.2).
class _ChangePagesDialog extends StatefulWidget {
  const _ChangePagesDialog({required this.initial});

  final int initial;

  @override
  State<_ChangePagesDialog> createState() => _ChangePagesDialogState();
}

class _ChangePagesDialogState extends State<_ChangePagesDialog> {
  static const _quickPages = <int>[1, 2, 5, 10, 20];

  late int _pages = widget.initial;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.groupChangePages),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final pages in _quickPages)
                ChoiceChip(
                  label: Text('$pages'),
                  selected: _pages == pages,
                  onSelected: (_) => setState(() => _pages = pages),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            l10n.groupChangePagesApplyTomorrow,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_pages),
          child: Text(l10n.groupCreateConfirm),
        ),
      ],
    );
  }
}

/// The subtitle line for a member: role and personal streak (PRD §8.3).
String _memberSubtitle(AppLocalizations l10n, bool isAdmin, int streak) =>
    '${isAdmin ? l10n.groupRoleAdmin : l10n.groupRoleMember} · '
    '${l10n.memberStreakDays(streak)}';

/// Formats a date as YYYY-MM-DD for the freeze note (plain temporary UI).
String _formatDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// A small icon for what a member did today (PRD §8.3).
class _DayStatus extends StatelessWidget {
  const _DayStatus({required this.status});

  final DayStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return switch (status) {
      DayStatus.finished => Icon(
        Icons.check_circle,
        color: scheme.primary,
        semanticLabel: l10n.groupFinishedToday,
      ),
      DayStatus.pending => Icon(
        Icons.schedule,
        color: scheme.onSurfaceVariant,
        semanticLabel: l10n.groupNotFinishedToday,
      ),
      DayStatus.missed => Icon(
        Icons.cancel_outlined,
        color: scheme.error,
        semanticLabel: l10n.groupMissedToday,
      ),
      DayStatus.frozen => Icon(
        Icons.ac_unit,
        color: scheme.tertiary,
        semanticLabel: l10n.groupFrozenToday,
      ),
      DayStatus.none => const SizedBox.shrink(),
    };
  }
}
