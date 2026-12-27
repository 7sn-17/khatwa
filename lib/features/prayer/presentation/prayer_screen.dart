import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;

import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/widget_reminder.dart';
import 'package:khatwa/features/prayer/presentation/prayer_entry_theme.dart';
import 'package:khatwa/features/prayer/presentation/prayer_share_image.dart';
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:khatwa/features/prayer/presentation/settings_screens.dart';
import 'package:khatwa/features/prayer/presentation/widgets_gallery.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Prayer feature shell: المواقيت | صلاتي with a floating app-surface bar.
/// Opens from the «عُدّة» gateway; back arrow returns there.
class PrayerScreen extends StatefulWidget {
  const PrayerScreen({super.key, required this.controller});
  final PrayerController controller;

  @override
  State<PrayerScreen> createState() => _PrayerScreenState();
}

class _PrayerScreenState extends State<PrayerScreen>
    with WidgetsBindingObserver {
  int _tab = 0;
  bool _precached = false;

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
    if (state == AppLifecycleState.resumed) {
      widget.controller.resumeTicker();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      widget.controller.pauseTicker();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    final width =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .round();
    // Decode the four heroes once at display width, on the frame after the
    // screen is up. Entering, leaving and returning then reuse the same bounded
    // image-cache entries instead of re-decoding a full-resolution JPEG.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final asset in <String>[
        'assets/prayer/hero_dawn.jpg',
        'assets/prayer/hero_day.jpg',
        'assets/prayer/hero_sunset.jpg',
        'assets/prayer/hero_night.jpg',
      ]) {
        if (!mounted) return;
        unawaited(
          precacheImage(ResizeImage(AssetImage(asset), width: width), context),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        return Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: _tab == 0
                    ? _TimesTab(controller: c)
                    : _TrackingTab(controller: c),
              ),
              Positioned(
                left: 20,
                right: 20,
                bottom: MediaQuery.paddingOf(context).bottom + 14,
                child: _GlassBar(
                  index: _tab,
                  onChanged: (i) => setState(() => _tab = i),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                child: _WidgetBatteryPromptSlot(controller: c),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// iOS-style liquid glass, tasteful: moderate blur/translucency, specular
/// top edge, sliding pill exactly aligned, no squash, no glow.
class _GlassBar extends StatelessWidget {
  const _GlassBar({required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int> onChanged;

  static const List<(IconData, String)> _items = [
    (LucideIcons.clock, 'المواقيت'),
    (LucideIcons.check, 'صلاتي'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.35);
    final barHeight = 64 * scale;
    return Container(
      height: barHeight,
      decoration: BoxDecoration(
        color: t.card.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: t.line),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: t.shadow,
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth / 2;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 340),
                  curve: Curves.easeOutCubic,
                  right: index * w + 5,
                  top: 5,
                  width: w - 10,
                  height: barHeight - 10,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: t.soft,
                      borderRadius: BorderRadius.circular(27),
                      border: Border.all(color: t.line),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < 2; i++)
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(32),
                          onTap: () => onChanged(i),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _items[i].$1,
                                size: 22,
                                color: i == index ? t.pri : t.muted,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _items[i].$2,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: i == index
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: i == index ? t.ink : t.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

IconData prayerIcon(Prayer p) => switch (p) {
  Prayer.fajr => LucideIcons.cloudMoon,
  Prayer.sunrise => LucideIcons.sunrise,
  Prayer.dhuhr => LucideIcons.sun,
  Prayer.asr => LucideIcons.cloudSun,
  Prayer.maghrib => LucideIcons.sunset,
  Prayer.isha => LucideIcons.moonStar,
};

class _Header extends StatefulWidget {
  const _Header({required this.controller, required this.onHero});
  final PrayerController controller;
  final bool onHero;

  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  bool _sharing = false;

  Future<void> _shareToday() async {
    if (_sharing) return;
    final c = widget.controller;
    final today = DateTime(c.now.year, c.now.month, c.now.day);
    setState(() => _sharing = true);
    try {
      final nativeHijri = await PrayerDevice.hijriLabel(today);
      final fallback = hijriFromGregorian(today);
      final hijri = nativeHijri != null && nativeHijri.trim().isNotEmpty
          ? nativeHijri.trim()
          : '${fallback.day} ${hijriMonthNames[fallback.month - 1]} '
                '${fallback.year} هـ';
      if (!mounted) return;
      final dateLabel = MaterialLocalizations.of(context).formatFullDate(today);
      final data = PrayerShareData(
        dateLabel: dateLabel,
        hijriLabel: hijri,
        location: c.settings.locationLabel,
        times: <Prayer, DateTime>{
          for (final prayer in obligatoryPrayers) prayer: c.today[prayer],
        },
        appName: AppConstants.appNameAr,
      );
      final ok = await PrayerTimesShare.share(data: data);
      if (!mounted || ok) return;
      KhatwaToast.show(
        context,
        title: 'تعذّر إنشاء صورة مواقيت الصلاة. حاول مرة أخرى.',
        type: ToastType.error,
      );
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: 'تعذّر إنشاء صورة مواقيت الصلاة. حاول مرة أخرى.',
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.onHero
        ? KhatwaTokens.dark.ink
        : KhatwaTokens.of(context).ink;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
        child: Row(
          children: [
            IconButton(
              icon: Icon(LucideIcons.arrowRight, color: fg),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: Text(
                'مواقيت الصلاة',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('prayer_share_button'),
              icon: _sharing
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: fg,
                      ),
                    )
                  : Icon(LucideIcons.share2, color: fg),
              tooltip: 'مشاركة مواقيت اليوم',
              onPressed: _sharing ? null : _shareToday,
            ),
            IconButton(
              key: const ValueKey('prayer_widgets_button'),
              icon: Icon(LucideIcons.layoutGrid, color: fg),
              tooltip: 'أدوات الصلاة',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PrayerTheme(
                    child: PrayerWidgetGalleryScreen(
                      controller: widget.controller,
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              icon: Icon(LucideIcons.settings, color: fg),
              tooltip: 'الإعدادات',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PrayerTheme(
                    child: PrayerSettingsScreen(controller: widget.controller),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimesTab extends StatelessWidget {
  const _TimesTab({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = KhatwaTokens.of(context);
    final bg = t.bg;
    final onPhoto = KhatwaTokens.dark.ink;
    final next = c.next;
    final today = c.today;
    final hijri = hijriFromGregorian(c.now);
    final total = next.time.difference(next.periodStart).inSeconds;
    final elapsed = c.now.difference(next.periodStart).inSeconds;
    final progress = total <= 0 ? 0.0 : (elapsed / total).clamp(0.0, 1.0);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        // Hero with gradient blend into the background.
        Stack(
          children: [
            SizedBox(
              height: 300,
              width: double.infinity,
              child: Image.asset(
                c.heroAsset,
                fit: BoxFit.cover,
                cacheWidth:
                    (MediaQuery.sizeOf(context).width *
                            MediaQuery.devicePixelRatioOf(context))
                        .round(),
                // Gradient fallback if the asset is missing: never crash.
                errorBuilder: (_, _, _) => DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[t.card2, t.card],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.45, 1.0],
                    colors: <Color>[
                      KhatwaTokens.dark.bg.withValues(alpha: 0.32),
                      KhatwaTokens.dark.bg.withValues(alpha: 0),
                      bg,
                    ],
                  ),
                ),
              ),
            ),
            Column(
              children: [
                _Header(controller: c, onHero: true),
                const SizedBox(height: 26),
                Text(
                  'الصلاة القادمة',
                  style: TextStyle(
                    color: onPhoto.withValues(alpha: 0.85),
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  next.prayer.arabic,
                  style: TextStyle(
                    color: onPhoto,
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  formatTimeAr(next.time),
                  style: TextStyle(
                    color: onPhoto,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'بعد ${formatCountdown(next.time.difference(c.now))}',
                  style: TextStyle(
                    color: onPhoto.withValues(alpha: 0.9),
                    fontSize: 15,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 64),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      backgroundColor: onPhoto.withValues(alpha: 0.35),
                      valueColor: AlwaysStoppedAnimation(t.gold),
                    ),
                  ),
                ),
                const SizedBox(height: 54),
              ],
            ),
          ],
        ),
        // Floating times card overlapping the hero edge.
        Transform.translate(
          offset: const Offset(0, -44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: t.line),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(LucideIcons.mapPin, size: 16, color: t.pri),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            c.settings.locationLabel,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        _HijriLabel(
                          date: c.now,
                          fallback:
                              '${hijri.day} '
                              '${hijriMonthNames[hijri.month - 1]} '
                              '${hijri.year} هـ',
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.onSurface
                                .withValues(alpha: 0.65),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final p in Prayer.values)
                      _PrayerRow(
                        prayer: p,
                        time: today[p],
                        isNext:
                            p == next.prayer && next.time.day == today.date.day,
                        mode:
                            c.settings.notifyModes[p] ??
                            PrayerNotifyMode.notification,
                        onMode: (m) => unawaited(c.setNotifyMode(p, m)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        _WidgetReminderSlot(controller: controller),
        const SizedBox(height: 70), // clear the floating glass bar
      ],
    );
  }
}

/// The gentle home-screen widget nudge shown while the member is looking at
/// the prayer countdown. It is a centred pop-up window (never a card under the
/// navigation bar), appears at most once every few days, never more than three
/// times, never when a widget is already placed, and never while another route
/// is on top; «لاحقاً» closes it and restarts the quiet interval.
class _WidgetReminderSlot extends StatefulWidget {
  const _WidgetReminderSlot({required this.controller});

  final PrayerController controller;

  @override
  State<_WidgetReminderSlot> createState() => _WidgetReminderSlotState();
}

class _WidgetReminderSlotState extends State<_WidgetReminderSlot> {
  Timer? _timer;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1200), _maybeShow);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _maybeShow() async {
    if (!mounted || _opening) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    try {
      final show = await PrayerWidgetReminder.shouldShowNow(
        now: widget.controller.now,
      );
      if (!mounted || !show || _opening) return;
      final current = ModalRoute.of(context);
      if (current != null && !current.isCurrent) return;
      await PrayerWidgetReminder.recordShown(now: widget.controller.now);
      if (!mounted) return;
      _opening = true;
      var openGallery = false;
      try {
        final result = await showKhatwaDialog<bool>(
          context,
          barrierLabel: 'لاحقاً',
          builder: (_) => const _WidgetReminderDialog(),
        );
        openGallery = result ?? false;
      } finally {
        _opening = false;
      }
      if (!mounted) return;
      if (openGallery) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PrayerTheme(
              child: PrayerWidgetGalleryScreen(controller: widget.controller),
            ),
          ),
        );
      } else {
        await PrayerWidgetReminder.dismiss(now: widget.controller.now);
      }
    } on Object {
      _opening = false;
      // A reminder is never worth disturbing the prayer screen.
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Asks the member to exempt Khatwa from battery optimisation when a home
/// screen prayer widget is placed but the exemption is still missing. The
/// prompt appears once when the prayer screen opens, explains why the widget
/// needs it, and always offers «لاحقاً» alongside the enable action.
class _WidgetBatteryPromptSlot extends StatefulWidget {
  const _WidgetBatteryPromptSlot({required this.controller});

  final PrayerController controller;

  @override
  State<_WidgetBatteryPromptSlot> createState() =>
      _WidgetBatteryPromptSlotState();
}

class _WidgetBatteryPromptSlotState extends State<_WidgetBatteryPromptSlot> {
  Timer? _timer;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 650), _maybeShow);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _maybeShow() async {
    if (!mounted || _checked) return;
    _checked = true;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    try {
      final instances = await PrayerDevice.widgetInstances();
      if (instances.isEmpty) return;
      final exempt = await PrayerDevice.isIgnoringBatteryOptimizations();
      if (exempt) return;
      if (!mounted) return;
      final current = ModalRoute.of(context);
      if (current != null && !current.isCurrent) return;
      final allow = await showKhatwaDialog<bool>(
        context,
        barrierLabel: 'لاحقاً',
        builder: (_) => const _WidgetBatteryPromptDialog(),
      );
      if (allow == true) {
        await widget.controller.scheduler.requestBatteryExemption();
      }
    } on Object {
      // A prompt is never worth disturbing the prayer screen.
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _WidgetBatteryPromptDialog extends StatelessWidget {
  const _WidgetBatteryPromptDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tok = KhatwaTokens.of(context);
    final accent = tok.isDark ? tok.pri : KhatwaColors.emerald;
    Widget reason(IconData icon, String text) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: accent.withValues(alpha: tok.isDark ? 0.22 : 0.10),
          ),
          child: Icon(icon, size: 16, color: accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              text,
              style: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 13.5,
                height: 1.55,
                color: tok.ink,
              ),
            ),
          ),
        ),
      ],
    );
    return KhatwaDialogCard(
      key: const ValueKey('widget_battery_prompt'),
      icon: LucideIcons.batteryCharging,
      title: l10n.prayerBatteryPromptTitle,
      subtitle: l10n.prayerBatteryPromptSubtitle,
      onClose: () => Navigator.of(context).pop(false),
      closeLabel: l10n.prayerBatteryPromptLater,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(
              color: tok.soft,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: tok.line),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                reason(
                  LucideIcons.layoutGrid,
                  l10n.prayerBatteryPromptPointWidget,
                ),
                const SizedBox(height: 10),
                reason(
                  LucideIcons.bellRing,
                  l10n.prayerBatteryPromptPointAlerts,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('widget_battery_prompt_allow'),
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(LucideIcons.batteryCharging, size: 18),
            label: Text(l10n.prayerBatteryPromptAllow),
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: tok.isDark ? tok.bg : Colors.white,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            key: const ValueKey('widget_battery_prompt_later'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              l10n.prayerBatteryPromptLater,
              style: TextStyle(color: tok.muted, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _WidgetReminderDialog extends StatelessWidget {
  const _WidgetReminderDialog();

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    return KhatwaDialogCard(
      key: const ValueKey('widget_reminder'),
      icon: LucideIcons.layoutGrid,
      title: 'جرّب أدوات الصلاة على شاشتك الرئيسية',
      subtitle: 'مواقيت الصلاة وورد اليوم أمامك دائماً.',
      onClose: () => Navigator.of(context).pop(false),
      closeLabel: 'لاحقاً',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          FilledButton.icon(
            key: const ValueKey('widget_reminder_add'),
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: const Text('إضافة أداة'),
            style: FilledButton.styleFrom(
              backgroundColor: tok.pri,
              foregroundColor: tok.isDark ? tok.bg : tok.card,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const ValueKey('widget_reminder_dismiss'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('لاحقاً', style: TextStyle(color: tok.muted)),
          ),
        ],
      ),
    );
  }
}

/// The Umm al-Qura Hijri date from the native channel (the single Hijri
/// source), falling back to the tabular label while it loads or if the
/// channel is unavailable. Fetches once per calendar day, not per rebuild —
/// the times tab rebuilds every second for the countdown.
class _HijriLabel extends StatefulWidget {
  const _HijriLabel({
    required this.date,
    required this.fallback,
    required this.style,
  });
  final DateTime date;
  final String fallback;
  final TextStyle style;

  @override
  State<_HijriLabel> createState() => _HijriLabelState();
}

class _HijriLabelState extends State<_HijriLabel> {
  String? _label;
  String? _forDay;

  String get _dayKey =>
      '${widget.date.year}-${widget.date.month}-${widget.date.day}';

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(_HijriLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_forDay != _dayKey) _fetch();
  }

  void _fetch() {
    final day = _dayKey;
    _forDay = day;
    unawaited(
      PrayerDevice.hijriLabel(widget.date).then((label) {
        if (!mounted || _forDay != day || label == null) return;
        setState(() => _label = label);
      }),
    );
  }

  @override
  Widget build(BuildContext context) =>
      Text(_label ?? widget.fallback, style: widget.style);
}

class _PrayerRow extends StatelessWidget {
  const _PrayerRow({
    required this.prayer,
    required this.time,
    required this.isNext,
    required this.mode,
    required this.onMode,
  });
  final Prayer prayer;
  final DateTime time;
  final bool isNext;
  final PrayerNotifyMode mode;
  final ValueChanged<PrayerNotifyMode> onMode;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final accent = t.pri;
    final muted = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.35);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: isNext ? t.soft : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            prayerIcon(prayer),
            size: 21,
            color: isNext
                ? accent
                : Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.6),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              prayer.arabic,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: isNext ? FontWeight.w800 : FontWeight.w500,
                color: isNext ? accent : null,
              ),
            ),
          ),
          Text(
            formatTimeAr(time),
            style: TextStyle(
              fontSize: 16,
              fontWeight: isNext ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            key: ValueKey('prayer_mode_${prayer.name}'),
            tooltip: 'وضع ${prayer.arabic}: ${mode.arabic}',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            icon: Icon(
              _modeIcon(mode),
              size: 19,
              color: mode == PrayerNotifyMode.silent ? muted : accent,
            ),
            onPressed: () => onMode(nextPrayerNotifyMode(mode)),
          ),
        ],
      ),
    );
  }
}

IconData _modeIcon(PrayerNotifyMode mode) => switch (mode) {
  PrayerNotifyMode.notification => LucideIcons.bell,
  PrayerNotifyMode.silent => LucideIcons.bellOff,
};

// ---------------------------------------------------------------------------
// صلاتي — tracking
// ---------------------------------------------------------------------------

const _weekdayNames = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
]; // DateTime.weekday 1..7

/// The circular completion control. It is deliberately animated: the ring
/// expands and the check pops when the member marks a prayer, and the control
/// settles back when it is unmarked.
class _PrayerCheck extends StatefulWidget {
  const _PrayerCheck({
    super.key,
    required this.completed,
    required this.accent,
    required this.onAccent,
    required this.onTap,
  });

  final bool completed;
  final Color accent;
  final Color onAccent;
  final VoidCallback onTap;

  @override
  State<_PrayerCheck> createState() => _PrayerCheckState();
}

class _PrayerCheckState extends State<_PrayerCheck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 430),
      value: widget.completed ? 1 : 0,
    );
  }

  @override
  void didUpdateWidget(_PrayerCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.completed && !oldWidget.completed) {
      _controller.forward(from: 0);
    } else if (!widget.completed && oldWidget.completed) {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final v = _controller.value;
        final pop = widget.completed
            ? 1 + 0.10 * Curves.easeOut.transform(v)
            : 1.0;
        return SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (widget.completed)
                Transform.scale(
                  scale: 0.7 + 0.8 * v,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: widget.accent.withValues(alpha: (1 - v) * 0.45),
                        width: 1.5,
                      ),
                    ),
                    child: const SizedBox(width: 42, height: 42),
                  ),
                ),
              Transform.scale(
                scale: pop,
                child: Material(
                  color: widget.completed ? widget.accent : t.card,
                  shape: CircleBorder(
                    side: BorderSide(
                      color: widget.completed ? widget.accent : t.line,
                      width: 1.4,
                    ),
                  ),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: widget.onTap,
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: Icon(
                        LucideIcons.check,
                        size: 20,
                        color: widget.onAccent.withValues(alpha: v),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TrackingTab extends StatelessWidget {
  const _TrackingTab({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = KhatwaTokens.of(context);
    final accent = t.pri;
    final onAccent = t.isDark ? t.bg : t.card;
    final today = DateTime(c.now.year, c.now.month, c.now.day);
    // Week starting Saturday (السبت .. الجمعة).
    final daysSinceSaturday = (today.weekday + 1) % 7;
    final saturday = today.subtract(Duration(days: daysSinceSaturday));
    final prayed = c.prayedOn(today);
    final times = c.today;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Header(controller: c, onHero: false),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 84,
                    height: 84,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                            begin: 0,
                            end: prayed.length / 5,
                          ),
                          duration: const Duration(milliseconds: 420),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, _) {
                            return CircularProgressIndicator(
                              value: value,
                              strokeWidth: 7,
                              backgroundColor: accent.withValues(alpha: 0.15),
                              valueColor: AlwaysStoppedAnimation(accent),
                            );
                          },
                        ),
                        Center(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            transitionBuilder: (child, animation) =>
                                ScaleTransition(
                                  scale: CurvedAnimation(
                                    parent: animation,
                                    curve: Curves.easeOutBack,
                                  ),
                                  child: child,
                                ),
                            child: Text(
                              '${prayed.length}/5',
                              key: ValueKey<int>(prayed.length),
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'صليت في المسجد ${prayed.length} من 5',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(LucideIcons.flame, size: 16, color: accent),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                'سلسلة ${c.streak} يوم',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.onSurface
                                      .withValues(alpha: 0.7),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              for (final p in obligatoryPrayers)
                Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: ListTile(
                    leading: Icon(prayerIcon(p), color: accent),
                    title: Text(
                      p.arabic,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(formatTimeAr(times[p])),
                    trailing: _PrayerCheck(
                      key: ValueKey('prayer_check_${p.name}'),
                      completed: prayed.containsKey(p),
                      accent: accent,
                      onAccent: onAccent,
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        unawaited(c.togglePrayed(p));
                      },
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              // Week row: السبت .. الجمعة with dates.
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final d = saturday.add(Duration(days: i));
                          final isToday = d == today;
                          final count = c.prayedOn(d).length;
                          return Column(
                            children: [
                              Text(
                                _weekdayNames[d.weekday - 1],
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isToday
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: isToday ? accent : null,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: count >= 5
                                      ? accent
                                      : accent.withValues(
                                          alpha: count == 0 ? 0.06 : 0.25,
                                        ),
                                  border: isToday
                                      ? Border.all(color: accent, width: 1.6)
                                      : null,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '${d.day}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: count >= 5 ? onAccent : null,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 96),
            ],
          ),
        ),
      ],
    );
  }
}
