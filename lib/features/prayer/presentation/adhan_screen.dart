import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/presentation/prayer_screen.dart'
    show prayerIcon;
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The full-screen adhan screen a scheduled alarm opens over the lock screen.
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
  StreamSubscription<String>? _warningSub;
  String? _warning;

  @override
  void initState() {
    super.initState();
    unawaited(PrayerDevice.enterAdhanWindow());
    _warningSub = widget.controller.player.warnings.listen((message) {
      if (!mounted) return;
      setState(() => _warning = message);
    });
    unawaited(_start());
  }

  @override
  void dispose() {
    unawaited(_warningSub?.cancel());
    unawaited(PrayerDevice.leaveAdhanWindow());
    super.dispose();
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

  String _assetFor(Prayer prayer) => switch (prayer) {
    Prayer.fajr => 'assets/prayer/hero_dawn.jpg',
    Prayer.dhuhr || Prayer.asr => 'assets/prayer/hero_day.jpg',
    Prayer.maghrib || Prayer.sunrise => 'assets/prayer/hero_sunset.jpg',
    Prayer.isha => 'assets/prayer/hero_night.jpg',
  };

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final tok = KhatwaTokens.of(context);
    final onPhoto = KhatwaTokens.dark.ink;
    final width =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .round();
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) unawaited(controller.player.stop());
      },
      child: Scaffold(
        backgroundColor: tok.bg,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              _assetFor(widget.prayer),
              fit: BoxFit.cover,
              cacheWidth: width,
              errorBuilder: (_, _, _) => DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[tok.hero, tok.bg],
                  ),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.42, 1.0],
                  colors: <Color>[
                    KhatwaTokens.dark.bg.withValues(alpha: 0.62),
                    KhatwaTokens.dark.bg.withValues(alpha: 0.30),
                    KhatwaTokens.dark.bg.withValues(alpha: 0.92),
                  ],
                ),
              ),
            ),
            SafeArea(
              child: AnimatedBuilder(
                animation: controller,
                builder: (context, _) {
                  final now = controller.now;
                  final timeText = formatTimeAr(
                    controller.today[widget.prayer],
                  );
                  final iqamaMinutes = controller.iqamaMinutesFor(
                    widget.prayer,
                  );
                  final iqamaAt = iqamaMinutes > 0
                      ? controller.today[widget.prayer].add(
                          Duration(minutes: iqamaMinutes),
                        )
                      : null;
                  final untilIqama = iqamaAt?.difference(now);
                  final next = controller.next;
                  final nextCountdown = formatCountdown(
                    next.time.difference(now),
                  );
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 24, 26),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(
                              LucideIcons.bellRing,
                              color: onPhoto.withValues(alpha: 0.9),
                              size: 19,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                controller.settings.locationLabel,
                                textAlign: TextAlign.start,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: onPhoto.withValues(alpha: 0.85),
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            Text(
                              formatTimeAr(now),
                              style: TextStyle(
                                color: onPhoto.withValues(alpha: 0.9),
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (_warning != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: tok.goldSoft.withValues(alpha: 0.95),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: tok.gold2),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    LucideIcons.triangleAlert,
                                    size: 20,
                                    color: tok.goldText,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _warning!,
                                      style: TextStyle(
                                        color: tok.goldText,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        const Spacer(),
                        Container(
                          width: 78,
                          height: 78,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: KhatwaTokens.dark.bg.withValues(alpha: 0.3),
                            border: Border.all(
                              color: tok.gold.withValues(alpha: 0.8),
                              width: 1.4,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            prayerIcon(widget.prayer),
                            color: tok.gold,
                            size: 34,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'حان وقت صلاة ${widget.prayer.arabic}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: onPhoto,
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          timeText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: tok.gold,
                            fontSize: 42,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${widget.prayer.arabic} · '
                          '${controller.settings.locationLabel}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: onPhoto.withValues(alpha: 0.82),
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: KhatwaTokens.dark.bg.withValues(alpha: 0.34),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: KhatwaTokens.dark.ink.withValues(
                                alpha: 0.18,
                              ),
                            ),
                          ),
                          child: Column(
                            children: [
                              if (untilIqama != null &&
                                  !untilIqama.isNegative) ...[
                                Text(
                                  'الإقامة بعد ${formatCountdown(untilIqama)}',
                                  style: TextStyle(
                                    color: onPhoto,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'وقت الإقامة ${formatTimeAr(iqamaAt!)}',
                                  style: TextStyle(
                                    color: onPhoto.withValues(alpha: 0.75),
                                    fontSize: 13,
                                  ),
                                ),
                              ] else if (iqamaAt != null &&
                                  !now.isBefore(iqamaAt)) ...[
                                Text(
                                  'أقيمت الصلاة',
                                  style: TextStyle(
                                    color: tok.gold,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'الصلاة القادمة ${next.prayer.arabic} '
                                  '${formatTimeAr(next.time)}',
                                  style: TextStyle(
                                    color: onPhoto.withValues(alpha: 0.78),
                                    fontSize: 13,
                                  ),
                                ),
                              ] else ...[
                                Text(
                                  'الصلاة القادمة ${next.prayer.arabic}',
                                  style: TextStyle(
                                    color: onPhoto.withValues(alpha: 0.78),
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'بعد $nextCountdown',
                                  style: TextStyle(
                                    color: onPhoto,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: _stopping ? null : _stop,
                          icon: const Icon(LucideIcons.square, size: 20),
                          label: const Text('إيقاف الأذان'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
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
                            minimumSize: const Size.fromHeight(54),
                            foregroundColor: onPhoto,
                            backgroundColor: KhatwaTokens.dark.bg.withValues(
                              alpha: 0.25,
                            ),
                            side: BorderSide(
                              color: onPhoto.withValues(alpha: 0.35),
                            ),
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
          ],
        ),
      ),
    );
  }
}
