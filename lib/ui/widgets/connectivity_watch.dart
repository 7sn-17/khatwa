import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
import 'package:khatwa/logic/providers/referral_provider.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// One quiet offline announcement per episode, plus the single adaptive retry
/// timer that notices when the connection comes back and syncs the queue.
///
/// The probe is only run on first frame, on resume, and on the adaptive timer
/// while actually offline — never as a poll while online. No periodic UI work,
/// no per-second ticker; one DNS lookup at a time (see connectivity_provider).
class ConnectivityWatch extends ConsumerStatefulWidget {
  /// Wraps the signed-in shell.
  const ConnectivityWatch({required this.child, super.key});

  /// The app below it, untouched.
  final Widget child;

  @override
  ConsumerState<ConnectivityWatch> createState() => _ConnectivityWatchState();
}

class _ConnectivityWatchState extends ConsumerState<ConnectivityWatch>
    with WidgetsBindingObserver {
  bool? _last;
  bool _probing = false;
  int _retryAttempt = 0;
  Timer? _retryTimer;
  DateTime? _announcedAt;

  static const Duration _quietFor = Duration(minutes: 2);
  static const List<Duration> _retryDelays = <Duration>[
    Duration(seconds: 8),
    Duration(seconds: 16),
    Duration(seconds: 32),
    Duration(seconds: 60),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_probe()));
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_probe());
    } else {
      _retryTimer?.cancel();
      _retryTimer = null;
    }
  }

  void _scheduleRetry() {
    if (!mounted) return;
    _retryTimer?.cancel();
    final delay = _retryDelays[_retryAttempt.clamp(0, _retryDelays.length - 1)];
    _retryAttempt++;
    _retryTimer = Timer(delay, () {
      if (mounted) unawaited(_probe());
    });
  }

  Future<void> _probe() async {
    if (_probing) return;
    _probing = true;
    try {
      final online = await ref.read(connectivityProvider.notifier).probe();
      if (!mounted) return;
      await _onAnswer(online, fromProbe: true);
    } finally {
      _probing = false;
    }
  }

  Future<void> _onAnswer(bool online, {required bool fromProbe}) async {
    final previous = _last;
    final changed = previous != online;
    _last = online;
    if (!online) {
      _scheduleRetry();
      if (changed || fromProbe) {
        _announceOfflineIfQuiet(previous: previous);
      }
      return;
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryAttempt = 0;
    if (changed || fromProbe) {
      await _syncAndRefresh(showDone: previous == false);
    }
  }

  Future<void> _syncAndRefresh({required bool showDone}) async {
    final engine = ref.read(offlineSyncProvider);
    final before = engine.pendingCount;
    ref.invalidate(pendingReferralProvider);
    unawaited(
      ref
          .read(pendingReferralProvider.future)
          .then<void>((_) {})
          .catchError((Object _) {}),
    );
    try {
      final summary = await engine.syncNow();
      if (!mounted) return;
      ref.read(offlineRevisionProvider.notifier).bump();
      KhatwaInvalidation.afterReconnect(ref.invalidate);
      await ref
          .read(offlineWorkSchedulerProvider)
          .syncSchedule(engine.pendingCount);
      if (!mounted) return;
      final hadPending = before > 0 || summary.hadWork;
      if (showDone && hadPending) {
        final l10n = AppLocalizations.of(context);
        KhatwaToast.show(
          context,
          title: l10n.offlineSyncDone,
          icon: LucideIcons.circleCheck,
          type: ToastType.success,
        );
      }
    } on Object {
      // Offline/weak network: keep the queue and let the next trigger retry.
      if (mounted) _scheduleRetry();
    }
  }

  void _announceOfflineIfQuiet({required bool? previous}) {
    if (!mounted) return;
    if (!shouldAnnounceOffline(previous: previous, online: false)) return;
    final now = DateTime.now();
    final last = _announcedAt;
    if (last != null && now.difference(last) < _quietFor) return;
    _announcedAt = now;
    final l10n = AppLocalizations.of(context);
    KhatwaToast.show(
      context,
      title: l10n.offlineTitle,
      detail: l10n.offlineBody,
      icon: LucideIcons.wifiOff,
      type: ToastType.warning,
      blocksBack: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    // State can also change from an action failing offline (markOffline).
    ref.listen<bool?>(connectivityProvider, (previous, next) {
      if (next == null || next == _last) return;
      unawaited(_onAnswer(next, fromProbe: false));
    });
    return widget.child;
  }
}
