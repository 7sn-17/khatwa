import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/router/app_router.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/open_today_provider.dart';
import 'package:khatwa/logic/providers/return_reminder_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Runs the «تذكير بالعودة» schedule at app start and on every return to the
/// foreground.
///
/// Every open cancels the previous batch and starts a fresh series (two days
/// later at 6:00 PM device time, then every three days). A tap on one of its
/// notifications opens the Today home screen. The channel lives only in
/// Android's system notification settings; no app settings reference it.
class ReturnReminderGate extends ConsumerStatefulWidget {
  /// Wraps [child] with the return-reminder lifecycle.
  const ReturnReminderGate({required this.child, super.key});

  /// The app content.
  final Widget child;

  @override
  ConsumerState<ReturnReminderGate> createState() => _ReturnReminderGateState();
}

class _ReturnReminderGateState extends ConsumerState<ReturnReminderGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(returnReminderServiceProvider).onReturnTapped = _openHome;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_prepare());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_scheduleIfSignedIn());
  }

  Future<void> _prepare() async {
    await ref.read(returnReminderServiceProvider).init();
    if (!mounted) return;
    await _scheduleIfSignedIn();
  }

  Future<void> _scheduleIfSignedIn() async {
    if (!mounted) return;
    final service = ref.read(returnReminderServiceProvider);
    if (ref.read(accountUserProvider) == null) {
      await service.cancelAll();
      return;
    }
    await service.resetAndSchedule();
  }

  void _openHome() {
    ref.read(openTodayProvider.notifier).request();
    ref.read(appRouterProvider).go('/');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AccountUser?>(accountUserProvider, (previous, next) {
      if (next == null) {
        unawaited(ref.read(returnReminderServiceProvider).cancelAll());
      } else {
        unawaited(ref.read(returnReminderServiceProvider).resetAndSchedule());
      }
    });
    return widget.child;
  }
}
