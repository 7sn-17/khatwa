import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The full-screen adhan screen a scheduled alarm opens.
///
/// It pauses any Quran recitation, plays the chosen voice through
/// [PrayerController.player], turns on the quiet mode for the prayer when the
/// member asked for it, and offers the two actions the alarm needs: stop, or
/// snooze five minutes. Back stops the sound too.
class PrayerAdhanScreen extends ConsumerStatefulWidget {
  const PrayerAdhanScreen({
    required this.controller,
    required this.prayer,
    this.voiceId,
    this.fullScreen = true,
    super.key,
  });

  final PrayerController controller;
  final Prayer prayer;
  final String? voiceId;
  final bool fullScreen;

  @override
  ConsumerState<PrayerAdhanScreen> createState() => _PrayerAdhanScreenState();
}

class _PrayerAdhanScreenState extends ConsumerState<PrayerAdhanScreen> {
  bool _started = false;
  bool _stopping = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    final controller = widget.controller;
    // Never let the recitation and the adhan talk over each other.
    try {
      final recitation = ref.read(recitationControllerProvider);
      if (recitation.status == RecitationStatus.playing) {
        unawaited(ref.read(recitationControllerProvider.notifier).toggle());
      }
    } on Object {
      // The recitation may not be mounted; nothing to pause.
    }
    final settings = controller.settings;
    if (settings.silentDuringPrayer) {
      unawaited(
        PrayerDevice.silenceFor(
          settings.silentDurationMinutes,
          vibrate: settings.vibration,
        ),
      );
    }
    final voiceId =
        widget.voiceId ??
        (widget.prayer == Prayer.fajr
            ? settings.fajrVoiceId
            : settings.adhanVoiceId);
    await controller.player.playAdhan(
      voiceId: voiceId,
      volume: settings.adhanVolume,
      vibrate: settings.vibration,
    );
  }

  Future<void> _stop() async {
    if (_stopping) return;
    _stopping = true;
    await widget.controller.player.stop();
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _snooze() async {
    if (_stopping) return;
    _stopping = true;
    await widget.controller.scheduler.snooze(
      widget.prayer,
      settings: widget.controller.settings,
    );
    await widget.controller.player.stop();
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final tok = KhatwaTokens.of(context);
    final timeText = formatTimeAr(controller.today[widget.prayer]);
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) unawaited(controller.player.stop());
      },
      child: Scaffold(
        backgroundColor: tok.bg,
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[tok.card2, tok.bg],
            ),
          ),
          child: SafeArea(
            child: AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
                  child: Column(
                    children: [
                      const Spacer(),
                      Icon(LucideIcons.bellRing, size: 54, color: tok.gold),
                      const SizedBox(height: 20),
                      Text(
                        'حان وقت صلاة ${widget.prayer.arabic}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: tok.ink,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        timeText,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: tok.goldText,
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        controller.settings.locationLabel,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: tok.muted, fontSize: 15),
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: _stopping ? null : _stop,
                        icon: const Icon(LucideIcons.square, size: 20),
                        label: const Text('إيقاف الأذان'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(54),
                          backgroundColor: tok.gold,
                          foregroundColor: KhatwaTokens.dark.bg,
                          textStyle: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _stopping ? null : _snooze,
                        icon: const Icon(LucideIcons.timer, size: 20),
                        label: const Text('تأجيل ٥ دقائق'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          foregroundColor: tok.ink,
                          side: BorderSide(color: tok.line),
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
