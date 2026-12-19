import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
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
/// first time, and runs the one combined permissions flow before the screen is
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
            unawaited(_maybePromptPermissions(controller));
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

  /// First entry: one combined flow for notifications, exact alarms, the
  /// full-screen adhan permission and location. The full-screen permission is
  /// asked here so the member never forgets it and the adhan cannot silently
  /// stay notification-only. If declined, a single gentle reminder is offered
  /// on the next entry — never again after that; Settings → الأذونات always
  /// shows the live state and lets them enable it later.
  Future<void> _maybePromptPermissions(PrayerController controller) async {
    if (!mounted) return;
    var firstRun = false;
    try {
      firstRun = !(await controller.permissionsPromptSeen());
    } on Object {
      firstRun = false;
    }
    if (firstRun) {
      try {
        await controller.markPermissionsPromptSeen();
      } on Object {
        // A store that cannot answer must not block the screen.
      }
      if (!mounted) return;
      final choice = await showKhatwaDialog<String>(
        context,
        barrierDismissible: false,
        builder: (_) => _PrayerPermissionsDialog(controller: controller),
      );
      try {
        await controller.markGpsPromptSeen();
      } on Object {
        // The location row was part of the same flow.
      }
      if (!mounted) return;
      if (choice == 'gps') {
        final ok = await controller.useGps();
        if (!mounted) return;
        if (!ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('لم يُسمح بالموقع — اختر مدينتك يدوياً'),
            ),
          );
          await _openLocationPicker(controller);
        }
      } else if (choice == 'manual') {
        await _openLocationPicker(controller);
      }
      return;
    }

    // Second entry at most: one gentle full-screen reminder if still refused.
    try {
      if (!(await controller.fullScreenRetrySeen())) {
        final allowed = await controller.scheduler.fullScreenIntentPermitted();
        if (!allowed) {
          await controller.markFullScreenRetrySeen();
          if (!mounted) return;
          final go = await showKhatwaDialog<bool>(
            context,
            builder: (dialogContext) => KhatwaDialogCard(
              icon: LucideIcons.maximize,
              title: 'تنبيهات الشاشة الكاملة',
              subtitle: 'حتى يظهر الأذان على شاشتك وقت الصلاة',
              child: KhatwaDialogBody(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KhatwaButton(
                      label: 'فتح الإعدادات',
                      icon: LucideIcons.settings,
                      expand: true,
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                    ),
                    const SizedBox(height: 10),
                    KhatwaButton(
                      label: 'لاحقاً',
                      kind: KhatwaButtonKind.ghost,
                      expand: true,
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                    ),
                  ],
                ),
              ),
            ),
          );
          if (go == true) {
            await controller.scheduler.requestFullScreenIntentPermission();
          }
        }
      }
    } on Object {
      // Permission state unavailable: the settings row remains the recovery.
    }
    if (!mounted) return;

    // Upgrade path: a device that saw the old GPS-only prompt still gets it.
    try {
      if (await controller.gpsPromptSeen()) return;
    } on Object {
      return;
    }
    await _maybePromptGps(controller);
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

/// The combined first-run permissions card. Each row states its purpose and
/// acts immediately; returning from a system settings screen refreshes the
/// statuses because the route observer watches for resume.
class _PrayerPermissionsDialog extends StatefulWidget {
  const _PrayerPermissionsDialog({required this.controller});
  final PrayerController controller;

  @override
  State<_PrayerPermissionsDialog> createState() =>
      _PrayerPermissionsDialogState();
}

class _PrayerPermissionsDialogState extends State<_PrayerPermissionsDialog>
    with WidgetsBindingObserver {
  bool? _notifications;
  bool? _exact;
  bool? _fullScreen;
  bool? _location;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<bool> _safe(Future<bool> future) async {
    try {
      return await future;
    } on Object {
      return false;
    }
  }

  Future<void> _refresh() async {
    final c = widget.controller;
    final values = await Future.wait<bool>([
      _safe(c.scheduler.notificationsPermitted()),
      _safe(c.scheduler.exactAlarmPermitted()),
      _safe(c.scheduler.fullScreenIntentPermitted()),
      _safe(c.location.hasPermission()),
    ]);
    if (!mounted) return;
    setState(() {
      _notifications = values[0];
      _exact = values[1];
      _fullScreen = values[2];
      _location = values[3];
    });
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _refresh();
    } on Object {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final sch = widget.controller.scheduler;
    return KhatwaDialogCard(
      icon: LucideIcons.shieldCheck,
      title: 'أذونات مواقيت الصلاة',
      subtitle:
          'لتعمل المواقيت والأذان كما ينبغي. يمكنك تغييرها لاحقاً من '
          'إعدادات الأذان.',
      child: KhatwaDialogBody(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _PermissionTile(
              icon: LucideIcons.bellRing,
              title: 'الإشعارات',
              line: 'ليصلك تنبيه الصلاة والأذان',
              granted: _notifications,
              actionLabel: 'تفعيل',
              busy: _busy,
              onAction: () =>
                  unawaited(_act(sch.requestNotificationPermission)),
            ),
            _PermissionTile(
              icon: LucideIcons.alarmClock,
              title: 'المنبهات الدقيقة',
              line: 'ليأتي الأذان في وقته',
              granted: _exact,
              actionLabel: 'فتح الإعدادات',
              busy: _busy,
              onAction: () => unawaited(_act(sch.requestExactAlarmPermission)),
            ),
            _PermissionTile(
              icon: LucideIcons.maximize,
              title: 'تنبيهات الشاشة الكاملة',
              line: 'حتى يظهر الأذان على شاشتك وقت الصلاة',
              granted: _fullScreen,
              actionLabel: 'فتح الإعدادات',
              busy: _busy,
              onAction: () =>
                  unawaited(_act(sch.requestFullScreenIntentPermission)),
            ),
            _PermissionTile(
              icon: LucideIcons.locateFixed,
              title: 'الموقع',
              line: 'لحساب المواقيت على جهازك فقط',
              granted: _location,
              actionLabel: 'استخدام موقعي',
              secondaryLabel: 'اختيار مدينة',
              busy: _busy,
              onAction: () => Navigator.of(context).pop('gps'),
              onSecondary: () => Navigator.of(context).pop('manual'),
            ),
            const SizedBox(height: 12),
            KhatwaButton(
              label: 'تم',
              expand: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(height: 4),
            Text(
              'يمكنك دائماً تفعيل أي إذن لاحقاً من إعدادات الأذان ← الأذونات.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: tok.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  const _PermissionTile({
    required this.icon,
    required this.title,
    required this.line,
    required this.granted,
    required this.actionLabel,
    required this.busy,
    required this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String line;
  final bool? granted;
  final String actionLabel;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final bool busy;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final done = granted == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tok.card2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tok.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: done ? tok.pri : tok.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      line,
                      style: TextStyle(fontSize: 12, color: tok.muted),
                    ),
                  ],
                ),
              ),
              if (done)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.check, size: 16, color: tok.pri),
                    const SizedBox(width: 3),
                    Text(
                      'مفعّل',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: tok.pri,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (!done) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton(
                  onPressed: busy ? null : onAction,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tok.pri,
                    side: BorderSide(color: tok.pri),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                  ),
                  child: Text(actionLabel),
                ),
                if (secondaryLabel != null)
                  TextButton(
                    onPressed: busy ? null : onSecondary,
                    style: TextButton.styleFrom(
                      foregroundColor: tok.muted,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                    child: Text(secondaryLabel!),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
