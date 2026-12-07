import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/ui/screens/groups/group_messages.dart';
import 'package:material_ui/material_ui.dart';

/// The user's groups: the home surface after sign-in (PRD §6.1, §6.2).
///
/// Warm, calm and quiet: each group shows the day's portion and where the group
/// is in the khatmah (the signature progress rail). One primary action (create,
/// the FAB); joining is the secondary app-bar action.
class GroupsScreen extends ConsumerWidget {
  /// Creates a [GroupsScreen].
  const GroupsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final groups = ref.watch(myGroupsProvider);
    final hasGroups = groups.value?.isNotEmpty ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.groupsTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.group_add_outlined),
            tooltip: l10n.groupJoinAction,
            onPressed: () => unawaited(_join(context, ref)),
          ),
          IconButton(
            icon: const Icon(Icons.person_outline),
            tooltip: l10n.profileTitle,
            onPressed: () => context.go('/profile'),
          ),
        ],
      ),
      floatingActionButton: hasGroups
          ? FloatingActionButton.extended(
              onPressed: () => unawaited(_create(context, ref)),
              icon: const Icon(Icons.add),
              label: Text(l10n.groupCreateAction),
            )
          : null,
      body: groups.when(
        loading: () => const _GroupsSkeleton(),
        error: (error, stackTrace) =>
            _GroupsError(onRetry: () => ref.invalidate(myGroupsProvider)),
        data: (list) {
          if (list.isEmpty) {
            return _GroupsEmpty(
              onCreate: () => unawaited(_create(context, ref)),
              onJoin: () => unawaited(_join(context, ref)),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            itemCount: list.length,
            separatorBuilder: (context, index) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final group = list[index];
              return _GroupRow(
                name: group.name,
                currentPage: group.currentGroupPage,
                pagesPerDay: group.pagesPerDay,
                onTap: () => context.go('/groups/${group.id}'),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final result = await showDialog<({String name, int pages})>(
      context: context,
      builder: (context) => const _CreateGroupDialog(),
    );
    if (result == null || !context.mounted) return;

    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(myGroupsProvider.notifier)
          .create(name: result.name, pagesPerDay: result.pages);
      if (context.mounted) _show(context, l10n.groupCreated);
    } on GroupException catch (error) {
      if (context.mounted) _show(context, groupErrorText(l10n, error.error));
    } on Object {
      if (context.mounted) _show(context, l10n.errorGeneric);
    }
  }

  Future<void> _join(BuildContext context, WidgetRef ref) async {
    final code = await showDialog<String>(
      context: context,
      builder: (context) => const _JoinGroupDialog(),
    );
    if (code == null || !context.mounted) return;

    final l10n = AppLocalizations.of(context);
    try {
      await ref.read(myGroupsProvider.notifier).join(code);
      if (context.mounted) _show(context, l10n.groupJoined);
    } on GroupException catch (error) {
      if (context.mounted) _show(context, groupErrorText(l10n, error.error));
    } on Object {
      if (context.mounted) _show(context, l10n.errorGeneric);
    }
  }

  void _show(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// One group: its name, the day's portion, and the khatmah progress rail.
class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.name,
    required this.currentPage,
    required this.pagesPerDay,
    required this.onTap,
  });

  final String name;
  final int currentPage;
  final int pagesPerDay;
  final VoidCallback onTap;

  /// The total number of pages in a khatmah (PRD §3.2 / §7.1).
  static const int _totalPages = 604;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final page = currentPage.clamp(0, _totalPages);
    final start = math.min(page + 1, _totalPages);
    final end = math.min(start + pagesPerDay - 1, _totalPages);

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.groupTodayRange(start, end),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _KhatmahRail(
                      page: page,
                      total: _totalPages,
                      label: l10n.groupPageProgress(page),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_left, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// The signature move: a slim rail showing where the group is in the 604-page
/// khatmah, with a gold marker at the current page. It conveys state, not
/// ornament, and animates once when the screen appears.
class _KhatmahRail extends StatelessWidget {
  const _KhatmahRail({
    required this.page,
    required this.total,
    required this.label,
  });

  final int page;
  final int total;
  final String label;

  static const double _zero = 0;
  static const double _one = 1;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fraction = math.min(_one, math.max(_zero, page / total));

    return Semantics(
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: fraction),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final filled = value * width;
                final left = math.min(
                  math.max(_zero, width - 12),
                  math.max(_zero, filled - 6),
                );
                return SizedBox(
                  height: 18,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Container(
                        height: 6,
                        width: width,
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      Container(
                        height: 6,
                        width: filled,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      Positioned(
                        left: left,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: scheme.tertiary,
                            shape: BoxShape.circle,
                            border: Border.all(color: scheme.surface, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// The empty state teaches what a group is and offers both entry points.
class _GroupsEmpty extends StatelessWidget {
  const _GroupsEmpty({required this.onCreate, required this.onJoin});

  final VoidCallback onCreate;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.menu_book_outlined,
                size: 40,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                l10n.groupsEmpty,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                l10n.groupsEmptyBody,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onCreate,
                icon: const Icon(Icons.add),
                label: Text(l10n.groupCreateAction),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: onJoin,
                icon: const Icon(Icons.group_add_outlined),
                label: Text(l10n.groupJoinAction),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A skeleton, not a spinner in the middle of content (Operate mode).
class _GroupsSkeleton extends StatelessWidget {
  const _GroupsSkeleton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
    );

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      itemCount: 3,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) => Card(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bar(140, 16),
              const SizedBox(height: 10),
              bar(200, 12),
              const SizedBox(height: 16),
              bar(double.infinity, 6),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupsError extends StatelessWidget {
  const _GroupsError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.errorGeneric, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: Text(l10n.groupRetry)),
          ],
        ),
      ),
    );
  }
}

class _CreateGroupDialog extends StatefulWidget {
  const _CreateGroupDialog();

  @override
  State<_CreateGroupDialog> createState() => _CreateGroupDialogState();
}

class _CreateGroupDialogState extends State<_CreateGroupDialog> {
  static const _quickPages = <int>[1, 2, 5, 10, 20];

  final TextEditingController _name = TextEditingController();
  int _pages = 1;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final canCreate = _name.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(l10n.groupCreateTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: 60, // matches the groups.name check constraint
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: l10n.groupNameLabel,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Text(l10n.groupPagesLabel),
          const SizedBox(height: 8),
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
          const SizedBox(height: 6),
          Text(
            l10n.groupPagesHint,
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
          onPressed: canCreate
              ? () =>
                    Navigator.of(context)
                        .pop((name: _name.text.trim(), pages: _pages))
              : null,
          child: Text(l10n.groupCreateConfirm),
        ),
      ],
    );
  }
}

class _JoinGroupDialog extends StatefulWidget {
  const _JoinGroupDialog();

  @override
  State<_JoinGroupDialog> createState() => _JoinGroupDialogState();
}

class _JoinGroupDialogState extends State<_JoinGroupDialog> {
  final TextEditingController _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.groupJoinTitle),
      content: TextField(
        controller: _code,
        autofocus: true,
        keyboardType: TextInputType.number,
        maxLength: 6,
        decoration: InputDecoration(
          labelText: l10n.groupCodeLabel,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _code.text.trim().length == 6
              ? () => Navigator.of(context).pop(_code.text.trim())
              : null,
          child: Text(l10n.groupJoinConfirm),
        ),
      ],
    );
  }
}
