import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';
import 'package:khatwa/logic/providers/reading_activity_provider.dart';
import 'package:khatwa/logic/providers/referral_provider.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Says it **once** when the phone loses its connection: «بعض الأزرار والمزايا
/// لن تعمل حتى يعود الاتصال» (owner, 2026-12-14).
///
/// It watches the two moments a member can learn this — the first frame of a
/// session (the app was opened with no connection) and every resume (they
/// turned it off, or walked into a dead zone) — and it is quiet the rest of the
/// time: only a **transition** is news, and the sentence is not repeated
/// while the phone stays offline. See [shouldAnnounceOffline].
///
/// The probe is a DNS lookup (no request, no payload) and it lives in
/// `connectivity_provider.dart`; there is no connectivity plugin in the
/// app, because the app's offline behaviour must never depend on the operating
/// system's opinion of the radio.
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
  /// The last answer, or null before the first probe.
  bool? _last;

  /// The last time the sentence was shown, so a flapping connection cannot turn
  /// one honest note into noise.
  DateTime? _announcedAt;

  static const Duration _quietFor = Duration(minutes: 2);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // After the first frame: the shell must be on screen before a toast is
    // inserted into its overlay.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_probe()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_probe());
  }

  Future<void> _probe() async {
    final online = await ref.read(connectivityProvider.notifier).probe();
    if (!mounted) return;

    final previous = _last;
    _last = online;

    // A code entered while offline lands the first moment there *is* a
    // connection: this is the pump the redeem modal promises. It used to have
    // no consumer at all, so the code waited on the device forever (owner's
    // report, 2026-12-15).
    if (online) {
      // Pages/adkhkar read offline are credited once when the connection
      // returns: drain the bounded reading queue (idempotent server side).
      unawaited(ref.read(readingActivitySyncProvider).syncPending());
      ref.invalidate(pendingReferralProvider);
      unawaited(
        ref
            .read(pendingReferralProvider.future)
            .then<void>((_) {})
            .catchError((Object _) {}),
      );
    }

    if (!shouldAnnounceOffline(previous: previous, online: online)) return;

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
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
