import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/prayer/application/prayer_launch.dart';
import 'package:khatwa/features/prayer/application/prayer_providers.dart';
import 'package:khatwa/features/prayer/presentation/adhan_screen.dart';
import 'package:khatwa/features/prayer/presentation/prayer_entry_screen.dart';
import 'package:khatwa/features/prayer/presentation/prayer_entry_theme.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// Listens for prayer notification launches and opens the right screen above
/// whatever is showing: the full-screen adhan for an alarm, the prayer section
/// for a reminder. It renders its child untouched.
class PrayerAdhanGate extends ConsumerStatefulWidget {
  const PrayerAdhanGate({
    required this.child,
    required this.navigatorKey,
    super.key,
  });

  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  ConsumerState<PrayerAdhanGate> createState() => _PrayerAdhanGateState();
}

class _PrayerAdhanGateState extends ConsumerState<PrayerAdhanGate> {
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    prayerLaunch.addListener(_handleLaunch);
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleLaunch());
  }

  @override
  void dispose() {
    prayerLaunch.removeListener(_handleLaunch);
    super.dispose();
  }

  void _handleLaunch() {
    final launch = prayerLaunch.value;
    if (launch == null || _opening) return;
    prayerLaunch.value = null;
    unawaited(_open(launch));
  }

  Future<void> _open(PrayerLaunch launch) async {
    _opening = true;
    try {
      final controller = ref.read(prayerControllerProvider);
      await controller.ready;
      if (!mounted) return;
      final navigator = widget.navigatorKey.currentState;
      if (navigator == null) return;
      if (launch.kind == PrayerLaunchKind.adhan && launch.prayer != null) {
        await navigator.push(
          KhatwaSubRoute<void>(
            builder: (_) => PrayerTheme(
              child: PrayerAdhanScreen(
                controller: controller,
                prayer: launch.prayer!,
                voiceId: launch.voiceId,
                fullScreen: launch.fullScreen,
              ),
            ),
          ),
        );
      } else {
        await navigator.push(
          KhatwaSubRoute<void>(builder: (_) => const PrayerEntryScreen()),
        );
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
