import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/ui/screens/wird/wird_messages.dart';
import 'package:material_ui/material_ui.dart';

/// Today's wird for one group: the pages, the finish button and undo (PRD §7).
///
/// Deliberately plain; the real design is a later phase. The pages and the day
/// always come from the server, never from the device clock.
class WirdScreen extends ConsumerStatefulWidget {
  /// Creates a [WirdScreen] for [groupId].
  const WirdScreen({super.key, required this.groupId});

  /// The group this wird belongs to.
  final String groupId;

  @override
  ConsumerState<WirdScreen> createState() => _WirdScreenState();
}

class _WirdScreenState extends ConsumerState<WirdScreen>
    with WidgetsBindingObserver {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Retry any offline finish as soon as the app comes back (PRD §7.4).
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(todayWirdProvider(widget.groupId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final group = ref.watch(groupProvider(widget.groupId));
    final wird = ref.watch(todayWirdProvider(widget.groupId));

    return Scaffold(
      appBar: AppBar(title: Text(group.value?.name ?? l10n.wirdTitle)),
      body: wird.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => _WirdError(
          onRetry: () => ref.invalidate(todayWirdProvider(widget.groupId)),
        ),
        data: (view) => _WirdBody(
          view: view,
          busy: _busy,
          onComplete: () => unawaited(_complete()),
          onUndo: () => unawaited(_undo()),
          onRefresh: () => ref.invalidate(todayWirdProvider(widget.groupId)),
        ),
      ),
    );
  }

  Future<void> _complete() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(todayWirdProvider(widget.groupId).notifier).complete();
      if (!mounted) return;
      final pending =
          ref.read(todayWirdProvider(widget.groupId)).value?.pendingSync ??
          false;
      _show(pending ? l10n.wirdPendingSync : l10n.wirdMarkedDone);
    } on WirdException catch (error) {
      if (mounted) _show(wirdErrorText(l10n, error.error));
    } on Object {
      if (mounted) _show(l10n.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(todayWirdProvider(widget.groupId).notifier).undo();
      if (mounted) _show(l10n.wirdUndone);
    } on WirdException catch (error) {
      if (mounted) _show(wirdErrorText(l10n, error.error));
    } on Object {
      if (mounted) _show(l10n.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _WirdBody extends StatelessWidget {
  const _WirdBody({
    required this.view,
    required this.busy,
    required this.onComplete,
    required this.onUndo,
    required this.onRefresh,
  });

  final WirdView view;
  final bool busy;
  final VoidCallback onComplete;
  final VoidCallback onUndo;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final startPage = view.startPage;
    final endPage = view.endPage;

    if (startPage == null || endPage == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.hourglass_empty, size: 40, color: scheme.primary),
              const SizedBox(height: 12),
              Text(l10n.wirdNoAssignment, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.wirdRefresh),
              ),
            ],
          ),
        ),
      );
    }

    final completed = view.isCompleted;
    final pageCount = endPage - startPage + 1;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          elevation: 0,
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radius),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  l10n.wirdTitle,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.wirdRange(startPage, endPage),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.wirdPageCount(pageCount),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                if (completed)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle, color: scheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        l10n.wirdCompletedTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  )
                else
                  FilledButton.icon(
                    onPressed: busy ? null : onComplete,
                    icon: const Icon(Icons.check),
                    label: Text(l10n.markWirdDone),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => context.push('/read/$startPage'),
          icon: const Icon(Icons.menu_book_outlined),
          label: Text(l10n.wirdRead),
        ),
        if (view.pendingSync) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.wirdPendingSync,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (completed) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: busy ? null : onUndo,
            icon: const Icon(Icons.undo),
            label: Text(l10n.wirdUndo),
          ),
        ],
      ],
    );
  }
}

class _WirdError extends StatelessWidget {
  const _WirdError({required this.onRetry});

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
