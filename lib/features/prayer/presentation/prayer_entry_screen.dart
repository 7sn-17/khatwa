import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/application/prayer_providers.dart';
import 'package:khatwa/features/prayer/presentation/prayer_entry_theme.dart';
import 'package:khatwa/features/prayer/presentation/prayer_screen.dart';
import 'package:khatwa/features/prayer/presentation/settings_screens.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The prayer section's entry: loads the controller, arms the feature the
/// first time, and offers the one-time GPS explanation before the screen is
/// used. Back returns to «عُدّة».
class PrayerEntryScreen extends ConsumerStatefulWidget {
  const PrayerEntryScreen({super.key});

  @override
  ConsumerState<PrayerEntryScreen> createState() => _PrayerEntryScreenState();
}

class _PrayerEntryScreenState extends ConsumerState<PrayerEntryScreen> {
  bool _prompted = false;
  bool _autoDownloadStarted = false;

  @override
  Widget build(BuildContext context) {
    final ready = ref.watch(prayerReadyProvider);
    return ready.when(
      loading: () => const PrayerLoadingScreen(),
      error: (_, _) => PrayerTheme(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowRight),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: const Text('مواقيت الصلاة'),
          ),
          body: const Center(
            child: Text('تعذّر فتح مواقيت الصلاة — أعد المحاولة.'),
          ),
        ),
      ),
      data: (controller) {
        if (!_prompted) {
          _prompted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            unawaited(_maybePromptGps(controller));
          });
        }
        if (!_autoDownloadStarted) {
          _autoDownloadStarted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final s = controller.settings;
            unawaited(
              ref
                  .read(adhanVoiceDownloadsProvider)
                  .autoDownload(
                    priority: <String>[s.adhanVoiceId, s.fajrVoiceId],
                  ),
            );
          });
        }
        return PrayerTheme(child: PrayerScreen(controller: controller));
      },
    );
  }

  Future<void> _maybePromptGps(PrayerController controller) async {
    if (!mounted) return;
    try {
      if (await controller.gpsPromptSeen()) return;
    } on Object {
      // A store that cannot answer must not block the screen.
      return;
    }
    if (!mounted) return;
    final choice = await showKhatwaDialog<String>(
      context,
      // The member must answer: use location, or pick a city. Back/dismiss
      // falls through to the city picker too — never a dead end.
      barrierDismissible: false,
      builder: (dialogContext) => KhatwaDialogCard(
        icon: LucideIcons.locateFixed,
        title: 'موقعك ومواقيت الصلاة',
        subtitle:
            'نستخدم موقعك لحساب المواقيت على جهازك فقط، ولا يُرسل إلى أي جهة.',
        child: KhatwaDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              KhatwaButton(
                label: 'استخدام موقعي الحالي',
                icon: LucideIcons.locateFixed,
                expand: true,
                onPressed: () => Navigator.of(dialogContext).pop('gps'),
              ),
              const SizedBox(height: 10),
              KhatwaButton(
                label: 'اختيار المدينة يدوياً',
                kind: KhatwaButtonKind.ghost,
                expand: true,
                onPressed: () => Navigator.of(dialogContext).pop('manual'),
              ),
            ],
          ),
        ),
      ),
    );
    try {
      await controller.markGpsPromptSeen();
    } on Object {
      // Showing it again next time is harmless.
    }
    if (!mounted) return;
    if (choice == 'gps') {
      final ok = await controller.useGps();
      if (!mounted) return;
      if (!ok) {
        // Refused (or location unavailable): go straight to the city picker,
        // so the screen can never sit on silently wrong times.
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('لم يُسمح بالموقع — اختر مدينتك يدوياً'),
          ),
        );
        await _openLocationPicker(controller);
      }
    } else {
      await _openLocationPicker(controller);
    }
  }

  Future<void> _openLocationPicker(PrayerController controller) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      KhatwaSubRoute<void>(
        builder: (_) =>
            PrayerTheme(child: PrayerLocationScreen(controller: controller)),
      ),
    );
  }
}
