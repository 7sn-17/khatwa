import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/application/prayer_providers.dart';
import 'package:khatwa/features/prayer/data/adhan_voices.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/custom_voice_store.dart';
import 'package:khatwa/features/prayer/data/cities.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/voice_store.dart';
import 'package:khatwa/features/prayer/presentation/record_voice.dart';
import 'package:khatwa/features/prayer/presentation/prayer_entry_theme.dart';
import 'package:khatwa/features/prayer/presentation/prayer_screen.dart'
    show prayerIcon;
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:khatwa/features/prayer/presentation/qibla_screen.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

Widget _scaffold(BuildContext context, String title, Widget body) {
  return Scaffold(
    appBar: AppBar(
      leading: IconButton(
        icon: const Icon(LucideIcons.arrowRight),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    ),
    body: body,
  );
}

void _push(BuildContext context, Widget screen) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => PrayerTheme(child: screen)));

/// Simplified summary list. Madhab is an inline segmented toggle — no
/// sub-screen. Every other row shows its value and opens its own screen.
class PrayerSettingsScreen extends StatelessWidget {
  const PrayerSettingsScreen({super.key, required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final s = c.settings;
        return _scaffold(
          context,
          'إعدادات الصلاة',
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _row(
                context,
                LucideIcons.mapPin,
                'الموقع',
                s.locationLabel,
                () => _push(context, PrayerLocationScreen(controller: c)),
              ),
              _row(
                context,
                LucideIcons.compass,
                'القبلة',
                'بوصلة القبلة واتجاه الكعبة',
                () => _push(context, QiblaScreen(controller: c)),
              ),
              _row(
                context,
                LucideIcons.globe,
                'طريقة الحساب',
                s.method.arabicName,
                () => _push(context, _MethodScreen(controller: c)),
              ),
              // مذهب العصر: inline toggle, no sub-screen.
              Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.cloudSun, size: 21),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'مذهب العصر',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SegmentedButton<AsrMadhab>(
                        segments: const [
                          ButtonSegment(
                            value: AsrMadhab.majority,
                            label: Text('الجمهور'),
                          ),
                          ButtonSegment(
                            value: AsrMadhab.hanafi,
                            label: Text('الحنفي'),
                          ),
                        ],
                        selected: {s.madhab},
                        showSelectedIcon: false,
                        onSelectionChanged: (v) => c.setMadhab(v.first),
                      ),
                    ],
                  ),
                ),
              ),
              _row(
                context,
                LucideIcons.slidersHorizontal,
                'تعديل الأوقات',
                _adjustmentsSummary(s),
                () => _push(context, _AdjustmentsScreen(controller: c)),
              ),
              _row(
                context,
                LucideIcons.bellRing,
                'الأذان والتنبيهات',
                '',
                () => _push(context, _AdhanScreen(controller: c)),
              ),
              _row(
                context,
                LucideIcons.timer,
                'الإقامة',
                _iqamaSummary(s),
                () => _push(context, _IqamaScreen(controller: c)),
              ),
              _row(
                context,
                LucideIcons.plane,
                'التحديث عند السفر',
                s.travelAutoUpdate ? 'مفعّل' : 'غير مفعّل',
                () => _push(context, _TravelScreen(controller: c)),
              ),
            ],
          ),
        );
      },
    );
  }

  String _iqamaSummary(PrayerSettings s) {
    final configured = <String>[];
    for (final p in obligatoryPrayers) {
      final minutes = s.iqamaMinutes[p] ?? s.iqamaReminderMinutes;
      if (minutes > 0) configured.add('${p.arabic} ${minutes}د');
    }
    return configured.isEmpty ? 'بدون إقامة' : configured.join(' · ');
  }

  String _adjustmentsSummary(PrayerSettings s) {
    final parts = <String>[];
    for (final p in Prayer.values) {
      final v = s.adjustments[p] ?? 0;
      if (v != 0) parts.add('${p.arabic} ${v > 0 ? '+' : ''}$v');
    }
    return parts.isEmpty ? 'بدون تعديل' : parts.join(' · ');
  }

  Widget _row(
    BuildContext context,
    IconData icon,
    String title,
    String value,
    VoidCallback onTap,
  ) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ListTile(
        leading: Icon(icon, size: 21),
        title: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        subtitle: value.isEmpty ? null : Text(value),
        trailing: const Icon(LucideIcons.chevronLeft, size: 19),
        onTap: onTap,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Location + city search
// ---------------------------------------------------------------------------

class PrayerLocationScreen extends StatefulWidget {
  const PrayerLocationScreen({required this.controller, super.key});
  final PrayerController controller;
  @override
  State<PrayerLocationScreen> createState() => PrayerLocationScreenState();
}

class PrayerLocationScreenState extends State<PrayerLocationScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final tok = KhatwaTokens.of(context);
    final query = _query.trim();
    final results = query.isEmpty
        ? allCities
        : searchCities(query, limit: allCities.length);
    // A flat list of country headers and city rows, so all 499 entries scroll
    // as one sheet and each country stays grouped.
    final entries = <Object>[];
    String? lastCountry;
    for (final city in results) {
      if (city.countryAr != lastCountry) {
        entries.add(city.countryAr);
        lastCountry = city.countryAr;
      }
      entries.add(city);
    }
    return _scaffold(
      context,
      'الموقع',
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'نستخدم موقعك لحساب المواقيت بدقة على جهازك فقط، '
                    'ولا يُرسل إلى أي جهة. إن رفضت الإذن يمكنك اختيار '
                    'مدينتك من القائمة.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () async {
                    final ok = await c.useGps();
                    if (!context.mounted) return;
                    if (ok) {
                      Navigator.of(context).maybePop();
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'تعذر تحديد الموقع — اختر مدينتك يدوياً',
                          ),
                        ),
                      );
                    }
                  },
                  icon: const Icon(LucideIcons.locateFixed, size: 19),
                  label: const Text('استخدام موقعي الحالي'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'ابحث عن مدينتك',
                    prefixIcon: const Icon(LucideIcons.search),
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Text(
                      'لا توجد مدينة بهذا الاسم',
                      style: TextStyle(color: tok.muted),
                    ),
                  )
                : ListView.builder(
                    key: const ValueKey('city_list'),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: entries.length,
                    itemBuilder: (context, i) {
                      final entry = entries[i];
                      if (entry is String) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                          child: Text(
                            entry,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: tok.goldText,
                            ),
                          ),
                        );
                      }
                      final city = entry as City;
                      final selected =
                          !c.settings.useGps &&
                          c.settings.city.nameAr == city.nameAr &&
                          c.settings.city.countryIso == city.countryIso;
                      return ListTile(
                        leading: const Icon(LucideIcons.mapPin, size: 19),
                        title: Text(city.nameAr),
                        trailing: selected
                            ? Icon(LucideIcons.check, color: tok.pri)
                            : null,
                        onTap: () async {
                          await c.selectCity(city);
                          if (context.mounted) {
                            Navigator.of(context).maybePop();
                          }
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Calculation method
// ---------------------------------------------------------------------------

class _MethodScreen extends StatelessWidget {
  const _MethodScreen({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final s = c.settings;
        return _scaffold(
          context,
          'طريقة الحساب',
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              for (final m in Methods.all)
                Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: ListTile(
                    title: Text(m.arabicName),
                    subtitle: Text(
                      m.ishaIntervalMinutes != null
                          ? 'فجر ${m.fajrAngle}° · عشاء بعد المغرب '
                                '${m.ishaIntervalMinutes} دقيقة'
                          : 'فجر ${m.fajrAngle}° · عشاء ${m.ishaAngle}°',
                    ),
                    trailing: s.method.id == m.id
                        ? Icon(
                            LucideIcons.check,
                            color: KhatwaTokens.of(context).pri,
                          )
                        : null,
                    onTap: () => c.setMethod(m),
                  ),
                ),
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'زوايا مخصصة',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (s.method.id == 'custom')
                            Icon(
                              LucideIcons.check,
                              color: KhatwaTokens.of(context).pri,
                            ),
                        ],
                      ),
                      _angleSlider(
                        context,
                        'زاوية الفجر',
                        s.customFajrAngle,
                        (v) => c.update((s) {
                          s.customFajrAngle = v;
                          s.method = Methods.custom(v, s.customIshaAngle);
                          s.methodOverridden = true;
                        }),
                      ),
                      _angleSlider(
                        context,
                        'زاوية العشاء',
                        s.customIshaAngle,
                        (v) => c.update((s) {
                          s.customIshaAngle = v;
                          s.method = Methods.custom(s.customFajrAngle, v);
                          s.methodOverridden = true;
                        }),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'قاعدة خطوط العرض العالية',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final r in HighLatitudeRule.values)
                            ChoiceChip(
                              label: Text(r.arabic),
                              selected: s.highLatitudeRule == r,
                              onSelected: (_) =>
                                  c.update((s) => s.highLatitudeRule = r),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _angleSlider(
    BuildContext context,
    String label,
    double value,
    ValueChanged<double> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(width: 86, child: Text(label)),
        Expanded(
          child: Slider(
            value: value,
            min: 10,
            max: 22,
            divisions: 48,
            label: '${value.toStringAsFixed(1)}°',
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 48,
          child: Text('${value.toStringAsFixed(1)}°', textAlign: TextAlign.end),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Per-prayer minute adjustments
// ---------------------------------------------------------------------------

class _AdjustmentsScreen extends StatelessWidget {
  const _AdjustmentsScreen({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final times = c.today;
        return _scaffold(
          context,
          'تعديل الأوقات',
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              for (final p in Prayer.values)
                Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: ListTile(
                    leading: Icon(prayerIcon(p)),
                    title: Text(p.arabic),
                    subtitle: Text(formatTimeAr(times[p])),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(LucideIcons.chevronLeft),
                          // minus (RTL: chevron points to decrease side)
                          onPressed: () => c.setAdjustment(
                            p,
                            (c.settings.adjustments[p] ?? 0) - 1,
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: Text(
                            '${(c.settings.adjustments[p] ?? 0) > 0 ? '+' : ''}'
                            '${c.settings.adjustments[p] ?? 0}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(LucideIcons.arrowRight),
                          onPressed: () => c.setAdjustment(
                            p,
                            (c.settings.adjustments[p] ?? 0) + 1,
                          ),
                        ),
                      ],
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

// ---------------------------------------------------------------------------
// Adhan & notifications (simplified, grouped one level down)
// ---------------------------------------------------------------------------

class _AdhanScreen extends StatelessWidget {
  const _AdhanScreen({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final s = c.settings;
        return _scaffold(
          context,
          'الأذان والتنبيهات',
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _group(
                context,
                LucideIcons.bellRing,
                'وضع الصلوات',
                '',
                () => _push(context, _PrayerModesScreen(controller: c)),
              ),
              _group(
                context,
                LucideIcons.music,
                'صوت الأذان',
                adhanVoices
                    .firstWhere(
                      (v) => v.id == s.adhanVoiceId,
                      orElse: () => adhanVoices.first,
                    )
                    .arabicName,
                () => _push(context, _VoiceScreen(controller: c)),
              ),
              _group(
                context,
                LucideIcons.alarmClock,
                'تنبيهات إضافية',
                '',
                () => _push(context, _ExtraAlertsScreen(controller: c)),
              ),
              _PermissionsAccordion(controller: c),
            ],
          ),
        );
      },
    );
  }

  Widget _group(
    BuildContext context,
    IconData icon,
    String title,
    String value,
    VoidCallback onTap,
  ) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ListTile(
        leading: Icon(icon, size: 21),
        title: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        subtitle: value.isEmpty ? null : Text(value),
        trailing: const Icon(LucideIcons.chevronLeft, size: 19),
        onTap: onTap,
      ),
    );
  }
}

/// The permissions are **part of this screen**, not a second route: tapping
/// «الأذونات» expands the exact-alarm and battery rows in place, so a member
/// can grant and re-check without losing the adhan settings behind a push.
class _PermissionsAccordion extends StatefulWidget {
  const _PermissionsAccordion({required this.controller});
  final PrayerController controller;

  @override
  State<_PermissionsAccordion> createState() => _PermissionsAccordionState();
}

class _PermissionsAccordionState extends State<_PermissionsAccordion>
    with WidgetsBindingObserver {
  bool _open = false;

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
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final sch = widget.controller.scheduler;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              key: const ValueKey('permissions_toggle'),
              borderRadius: BorderRadius.circular(18),
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: Row(
                  children: [
                    const Icon(LucideIcons.shieldCheck, size: 21),
                    const SizedBox(width: 16),
                    const Expanded(
                      child: Text(
                        'الأذونات',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: 20,
                      color: t.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    key: const ValueKey('permissions_content'),
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    child: Column(
                      children: [
                        Divider(height: 1, color: t.line),
                        _permRow(
                          context,
                          LucideIcons.bellRing,
                          'الإشعارات',
                          sch.notificationsPermitted,
                          sch.requestNotificationPermission,
                        ),
                        _permRow(
                          context,
                          LucideIcons.alarmClock,
                          'المنبه الدقيق',
                          sch.exactAlarmPermitted,
                          sch.requestExactAlarmPermission,
                        ),
                        _permRow(
                          context,
                          LucideIcons.batteryCharging,
                          'استثناء البطارية',
                          sch.batteryExemptionGranted,
                          sch.requestBatteryExemption,
                        ),
                        _permRow(
                          context,
                          LucideIcons.maximize,
                          'شاشة الأذان الكاملة',
                          sch.fullScreenIntentPermitted,
                          sch.requestFullScreenIntentPermission,
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                          child: Text(
                            'بدون إذن الإشعارات أو المنبه الدقيق تبقى المواقيت '
                            'تعمل، وتُجدول التنبيهات بأقل دقة متاحة.',
                            style: TextStyle(fontSize: 13, color: t.muted),
                          ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _permRow(
    BuildContext context,
    IconData icon,
    String title,
    Future<bool> Function() status,
    Future<void> Function() request,
  ) {
    final t = KhatwaTokens.of(context);
    return FutureBuilder<bool>(
      future: status(),
      builder: (context, snap) {
        final granted = snap.data ?? false;
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          leading: Icon(icon, size: 21),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(granted ? 'مفعّل' : 'غير مفعّل'),
          trailing: granted
              ? Icon(LucideIcons.check, color: t.pri)
              : FilledButton(
                  onPressed: () async {
                    await request();
                    if (mounted) setState(() {});
                  },
                  child: const Text('تفعيل'),
                ),
        );
      },
    );
  }
}

class _PrayerModesScreen extends StatelessWidget {
  const _PrayerModesScreen({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => _scaffold(
        context,
        'وضع الصلوات',
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            for (final p in obligatoryPrayers)
              Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(prayerIcon(p), size: 20),
                          const SizedBox(width: 10),
                          Text(
                            p.arabic,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<PrayerNotifyMode>(
                        segments: [
                          for (final m in PrayerNotifyMode.values)
                            ButtonSegment(value: m, label: Text(m.arabic)),
                        ],
                        selected: {c.settings.notifyModes[p]!},
                        showSelectedIcon: false,
                        onSelectionChanged: (v) =>
                            unawaited(c.setNotifyMode(p, v.first)),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VoiceScreen extends ConsumerStatefulWidget {
  const _VoiceScreen({required this.controller});
  final PrayerController controller;

  @override
  ConsumerState<_VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends ConsumerState<_VoiceScreen> {
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<String>? _warningSub;
  String? _previewId;
  bool _playing = false;
  int _previewToken = 0;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(adhanVoiceDownloadsProvider).load());
    unawaited(ref.read(customAdhanLibraryProvider).load());
    _playingSub = widget.controller.player.previewPlaying.listen((playing) {
      if (!mounted) return;
      if (_previewId != null && playing != _playing) {
        setState(() => _playing = playing);
      }
    });
    _warningSub = widget.controller.player.warnings.listen((message) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    });
  }

  @override
  void dispose() {
    unawaited(_playingSub?.cancel());
    unawaited(_warningSub?.cancel());
    _previewToken++;
    if (_previewId != null) {
      unawaited(widget.controller.player.stop());
    }
    super.dispose();
  }

  String _subtitle(AdhanVoice voice, VoiceDownloadStatus status) {
    if (voice.isCustom) {
      if (!CustomAdhanLibrary.fileAvailable(voice)) {
        return 'الملف غير موجود — سيُستخدم صوت النظام';
      }
      return 'صوت خاص على الجهاز — لا يُرسل إلى أي جهة';
    }
    switch (status.phase) {
      case VoiceDownloadPhase.stored:
        return 'محمّل على الجهاز — يعمل بلا إنترنت';
      case VoiceDownloadPhase.downloading:
        final f = status.fraction;
        final pct = f == null ? '' : ' · ${(f * 100).round()}%';
        return 'جارٍ التنزيل…$pct';
      case VoiceDownloadPhase.paused:
        return 'التنزيل متوقف مؤقتاً — يمكنك المتابعة';
      case VoiceDownloadPhase.failed:
        return 'تعذّر التنزيل — أعد المحاولة';
      case VoiceDownloadPhase.notStarted:
        final bytes = voice.bytes;
        if (bytes == null) return 'تنزيل مرة واحدة';
        final megabytes = (bytes / (1024 * 1024)).toStringAsFixed(1);
        return 'تنزيل مرة واحدة · $megabytes م.ب';
    }
  }

  Future<void> _togglePreview(AdhanVoice voice) async {
    final downloads = ref.read(adhanVoiceDownloadsProvider);
    final player = widget.controller.player;
    if (voice.isCustom && !CustomAdhanLibrary.fileAvailable(voice)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الملف غير موجود — احذف الصوت أو أعد إضافته.'),
        ),
      );
      return;
    }
    if (_previewId == voice.id) {
      _previewToken++;
      await player.stop();
      if (!mounted) return;
      setState(() {
        _previewId = null;
        _playing = false;
      });
      return;
    }
    final token = ++_previewToken;
    if (_previewId != null) await player.stop();
    if (!mounted) return;
    setState(() {
      _previewId = voice.id;
      _playing = false;
    });
    if (!voice.isCustom && !downloads.isStored(voice.id)) {
      // Selecting a voice prioritises this download; an already running
      // transfer is shared, never restarted.
      final ok = await downloads.download(voice.id);
      if (!ok || !mounted || token != _previewToken) return;
    }
    if (!mounted || token != _previewToken) return;
    await player.playPreview(voice.id, widget.controller.settings.adhanVolume);
    if (!mounted || token != _previewToken) return;
    setState(() {
      _previewId = null;
      _playing = false;
    });
  }

  Widget _downloadControl(AdhanVoice voice, VoiceDownloadStatus status) {
    if (voice.isCustom) return const SizedBox.shrink();
    final downloads = ref.read(adhanVoiceDownloadsProvider);
    if (status.phase == VoiceDownloadPhase.stored) {
      return const SizedBox.shrink();
    }
    if (status.phase == VoiceDownloadPhase.downloading) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              value: status.fraction,
              strokeWidth: 2.6,
            ),
          ),
          IconButton(
            key: ValueKey('pause_${voice.id}'),
            visualDensity: VisualDensity.compact,
            tooltip: 'إيقاف مؤقت',
            icon: const Icon(LucideIcons.pause, size: 18),
            onPressed: () => downloads.pause(voice.id),
          ),
          IconButton(
            key: ValueKey('cancel_${voice.id}'),
            visualDensity: VisualDensity.compact,
            tooltip: 'إلغاء التنزيل',
            icon: const Icon(LucideIcons.x, size: 18),
            onPressed: () => unawaited(downloads.cancel(voice.id)),
          ),
        ],
      );
    }
    if (status.phase == VoiceDownloadPhase.paused) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            key: ValueKey('resume_${voice.id}'),
            onPressed: () => unawaited(downloads.download(voice.id)),
            child: const Text('متابعة'),
          ),
          IconButton(
            key: ValueKey('cancel_${voice.id}'),
            visualDensity: VisualDensity.compact,
            tooltip: 'إلغاء التنزيل',
            icon: const Icon(LucideIcons.x, size: 18),
            onPressed: () => unawaited(downloads.cancel(voice.id)),
          ),
        ],
      );
    }
    return TextButton(
      onPressed: () => unawaited(downloads.download(voice.id)),
      child: Text(
        status.phase == VoiceDownloadPhase.failed ? 'إعادة' : 'تنزيل',
      ),
    );
  }

  Future<String?> _askName({
    required String title,
    required String initial,
  }) async {
    final name = TextEditingController(text: initial);
    final result = await showKhatwaDialog<String>(
      context,
      builder: (dialogContext) => KhatwaDialogCard(
        icon: LucideIcons.tag,
        title: title,
        subtitle: 'الاسم يظهر في قائمة الأصوات وفي إشعار التشغيل.',
        child: KhatwaDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: 'مثال: أذان المسجد',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              KhatwaButton(
                label: 'حفظ',
                icon: LucideIcons.check,
                expand: true,
                onPressed: () =>
                    Navigator.of(dialogContext).pop(name.text.trim()),
              ),
            ],
          ),
        ),
      ),
    );
    name.dispose();
    return result;
  }

  Future<void> _addMp3() async {
    final library = ref.read(customAdhanLibraryProvider);
    final picked = await library.pickMp3();
    if (!mounted || picked == null) return;
    final name = await _askName(title: 'اسم صوت الأذان', initial: picked.name);
    if (!mounted) return;
    if (name == null || name.isEmpty) {
      try {
        final file = File(picked.path);
        if (file.existsSync()) file.deleteSync();
      } on Object {
        // The unused copy is harmless.
      }
      return;
    }
    final voice = await library.addVoice(
      path: picked.path,
      name: name,
      recording: false,
    );
    if (!mounted || voice == null) return;
    await widget.controller.rescheduleNow();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('أُضيف «$name» إلى أصواتك.')));
  }

  Future<void> _openRecorder() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PrayerTheme(
          child: CustomAdhanRecordingScreen(controller: widget.controller),
        ),
      ),
    );
  }

  Future<void> _assign(AdhanVoice voice, {required bool fajr}) async {
    final downloads = ref.read(adhanVoiceDownloadsProvider);
    if (!voice.isCustom && !downloads.isStored(voice.id)) {
      unawaited(downloads.download(voice.id));
    }
    await widget.controller.update((s) {
      if (fajr) {
        s.fajrVoiceId = voice.id;
      } else {
        s.adhanVoiceId = voice.id;
      }
    });
  }

  Future<void> _delete(AdhanVoice voice) async {
    final confirmed = await showKhatwaDialog<bool>(
      context,
      builder: (dialogContext) => KhatwaDialogCard(
        icon: LucideIcons.trash2,
        title: 'حذف «${voice.arabicName}»؟',
        subtitle:
            'سيُحذف الملف من جهازك. إن كان مستخدماً في الأذان سيعود الصوت '
            'الافتراضي تلقائياً.',
        child: KhatwaDialogBody(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              KhatwaButton(
                label: 'حذف',
                icon: LucideIcons.trash2,
                kind: KhatwaButtonKind.primary,
                expand: true,
                onPressed: () => Navigator.of(dialogContext).pop(true),
              ),
              const SizedBox(height: 10),
              KhatwaButton(
                label: 'إلغاء',
                kind: KhatwaButtonKind.ghost,
                expand: true,
                onPressed: () => Navigator.of(dialogContext).pop(false),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    if (_previewId == voice.id) {
      _previewToken++;
      await widget.controller.player.stop();
      if (mounted) {
        setState(() {
          _previewId = null;
          _playing = false;
        });
      }
    }
    await widget.controller.update((s) {
      final fallback = CustomAdhanLibrary.fallbackAfterRemoving(
        removedId: voice.id,
        fajrVoiceId: s.fajrVoiceId,
        adhanVoiceId: s.adhanVoiceId,
      );
      s.fajrVoiceId = fallback.fajrVoiceId;
      s.adhanVoiceId = fallback.adhanVoiceId;
    });
    await ref.read(customAdhanLibraryProvider).removeVoice(voice.id);
    await widget.controller.rescheduleNow();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('حُذف الصوت.')));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final downloads = ref.watch(adhanVoiceDownloadsProvider);
    final custom = ref.watch(customAdhanLibraryProvider);
    final tok = KhatwaTokens.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[c, downloads, custom]),
      builder: (context, _) {
        final s = c.settings;
        final voices = allAdhanVoices;
        return _scaffold(
          context,
          'صوت الأذان',
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(
                  'تُنزَّل الأصوات مرة واحدة وتُحفظ على جهازك، ويمكنك إيقاف '
                  'التنزيل أو إلغاؤه من صف الصوت. حتى يكتمل التنزيل يعمل '
                  'المنبه بصوت النظام الافتراضي.',
                  style: TextStyle(fontSize: 13, color: tok.muted),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('add_custom_mp3'),
                      onPressed: _addMp3,
                      icon: const Icon(LucideIcons.fileAudio, size: 18),
                      label: const Text('إضافة MP3'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('record_custom_voice'),
                      onPressed: _openRecorder,
                      icon: const Icon(LucideIcons.mic, size: 18),
                      label: const Text('تسجيل صوتي'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final v in voices)
                Builder(
                  builder: (context) {
                    final status = downloads.statusOf(v.id);
                    final isFajr = s.fajrVoiceId == v.id;
                    final isGeneral = s.adhanVoiceId == v.id;
                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                        leading: IconButton(
                          key: ValueKey('preview_${v.id}'),
                          tooltip: _previewId == v.id && _playing
                              ? 'إيقاف المعاينة'
                              : 'معاينة الصوت',
                          icon: Icon(
                            _previewId == v.id && _playing
                                ? LucideIcons.pause
                                : LucideIcons.play,
                            color: _previewId == v.id ? tok.pri : null,
                          ),
                          onPressed: () => unawaited(_togglePreview(v)),
                        ),
                        title: Text(
                          v.arabicName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _subtitle(v, status),
                              style: TextStyle(
                                fontSize: 12,
                                color:
                                    v.isCustom &&
                                        !CustomAdhanLibrary.fileAvailable(v)
                                    ? tok.danger
                                    : tok.muted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                FilterChip(
                                  key: ValueKey('assign_fajr_${v.id}'),
                                  label: const Text('الفجر'),
                                  selected: isFajr,
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  onSelected: (_) =>
                                      unawaited(_assign(v, fajr: true)),
                                ),
                                FilterChip(
                                  key: ValueKey('assign_general_${v.id}'),
                                  label: const Text('باقي الصلوات'),
                                  selected: isGeneral,
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  onSelected: (_) =>
                                      unawaited(_assign(v, fajr: false)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _downloadControl(v, status),
                            if (v.isCustom)
                              IconButton(
                                key: ValueKey('delete_${v.id}'),
                                visualDensity: VisualDensity.compact,
                                tooltip: 'حذف الصوت',
                                icon: Icon(
                                  LucideIcons.trash2,
                                  size: 18,
                                  color: tok.danger,
                                ),
                                onPressed: () => unawaited(_delete(v)),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.volume2, size: 20),
                      const SizedBox(width: 8),
                      const Text('مستوى الصوت'),
                      Expanded(
                        child: Slider(
                          value: s.adhanVolume,
                          onChanged: (v) => c.update(
                            (s) => s.adhanVolume = v,
                            reschedule: false,
                          ),
                        ),
                      ),
                    ],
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

class _ExtraAlertsScreen extends StatelessWidget {
  const _ExtraAlertsScreen({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final s = c.settings;
        return _scaffold(
          context,
          'تنبيهات إضافية',
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _minutesRow(
                context,
                'تنبيه قبل الأذان',
                s.preAdhanReminderMinutes,
                (v) => c.update((s) => s.preAdhanReminderMinutes = v),
              ),
              _switchRow(
                context,
                LucideIcons.cloudMoon,
                'منبه الفجر الخاص',
                s.fajrSpecialAlarm,
                (v) => c.update((s) => s.fajrSpecialAlarm = v),
              ),
              _switchRow(
                context,
                LucideIcons.calendar,
                'تنبيه الجمعة',
                s.fridayReminder,
                (v) => c.update((s) => s.fridayReminder = v),
              ),
              _switchRow(
                context,
                LucideIcons.vibrate,
                'الاهتزاز',
                s.vibration,
                (v) => c.update((s) => s.vibration = v),
              ),
              _switchRow(
                context,
                LucideIcons.bellRing,
                'شاشة الأذان الكاملة',
                s.fullScreenAdhan,
                (v) => c.update((s) => s.fullScreenAdhan = v),
              ),
              _switchRow(
                context,
                LucideIcons.moon,
                'الوضع الصامت وقت الصلاة',
                s.silentDuringPrayer,
                (v) => c.update((s) => s.silentDuringPrayer = v),
              ),
              if (s.silentDuringPrayer)
                _minutesRow(
                  context,
                  'مدة الصامت',
                  s.silentDurationMinutes,
                  (v) => c.update((s) => s.silentDurationMinutes = v),
                ),
            ],
          ),
        );
      },
    );
  }
}

Widget _switchRow(
  BuildContext context,
  IconData icon,
  String title,
  bool value,
  ValueChanged<bool> onChanged,
) {
  return Card(
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    child: SwitchListTile(
      secondary: Icon(icon, size: 21),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      value: value,
      onChanged: onChanged,
    ),
  );
}

Widget _minutesRow(
  BuildContext context,
  String title,
  int value,
  ValueChanged<int> onChanged,
) {
  return Card(
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    child: ListTile(
      leading: const Icon(LucideIcons.timer, size: 21),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(LucideIcons.chevronLeft),
            onPressed: value <= 0 ? null : () => onChanged(value - 5),
          ),
          SizedBox(
            width: 74,
            child: Text(
              value == 0 ? 'بدون' : '$value دقيقة',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            icon: const Icon(LucideIcons.arrowRight),
            onPressed: value >= 60 ? null : () => onChanged(value + 5),
          ),
        ],
      ),
    ),
  );
}

class _IqamaScreen extends StatelessWidget {
  const _IqamaScreen({required this.controller});
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final tok = KhatwaTokens.of(context);
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => _scaffold(
        context,
        'الإقامة',
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
              child: Text(
                'حدّد لكل صلاة كم دقيقة تفصل بين الأذان والإقامة. '
                'تظهر الإقامة في شاشة الأذان وفي أدوات الصلاة، '
                'وإن لم تُحدَّد لصلاة فلا تظهر لها إقامة.',
                style: TextStyle(fontSize: 13, color: tok.muted),
              ),
            ),
            for (final p in obligatoryPrayers)
              _minutesRow(
                context,
                'إقامة ${p.arabic}',
                c.iqamaMinutesFor(p),
                (v) => unawaited(c.setIqamaMinutes(p, v)),
              ),
          ],
        ),
      ),
    );
  }
}

class _TravelScreen extends StatefulWidget {
  const _TravelScreen({required this.controller});
  final PrayerController controller;

  @override
  State<_TravelScreen> createState() => _TravelScreenState();
}

class _TravelScreenState extends State<_TravelScreen>
    with WidgetsBindingObserver {
  bool _backgroundGranted = false;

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

  Future<void> _refresh() async {
    final controller = widget.controller;
    final granted = await controller.location.hasBackgroundPermission();
    await controller.travel?.sync(controller.settings);
    if (!mounted) return;
    setState(() => _backgroundGranted = granted);
  }

  Future<void> _toggle(bool value) async {
    final controller = widget.controller;
    if (!value) {
      await controller.update((s) => s.travelAutoUpdate = false);
      await _refresh();
      return;
    }
    var granted = await controller.location.hasPermission();
    if (!granted) granted = await controller.location.requestPermission();
    if (!mounted) return;
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يلزم السماح بالموقع لتفعيل التحديث عند السفر'),
        ),
      );
      return;
    }
    await controller.update((s) => s.travelAutoUpdate = true);
    await _refresh();
  }

  Future<void> _openBackgroundSettings() async {
    await widget.controller.location.openAppSettings();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => _scaffold(
        context,
        'التحديث عند السفر',
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: const Icon(LucideIcons.plane, size: 21),
                    title: const Text(
                      'تحديث الموقع تلقائياً عند السفر',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    value: c.settings.travelAutoUpdate,
                    onChanged: _toggle,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Text(
                      'عند تفعيله نفحص موقعك مرة كل ساعة على الأكثر، '
                      'ونعيد حساب المواقيت وجدولة التنبيهات عند انتقالك '
                      'أكثر من 20 كم — بلا تتبّع مستمر. يتطلب السماح '
                      'بالموقع «طوال الوقت».',
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurface
                            .withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: ListTile(
                leading: const Icon(LucideIcons.mapPin, size: 21),
                title: const Text(
                  'إذن الموقع «طوال الوقت»',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  _backgroundGranted
                      ? 'مفعّل — يتحدّث تلقائياً عند السفر'
                      : 'غير مفعّل — افتح الإعدادات واختر «السماح دائمًا»',
                ),
                trailing: _backgroundGranted
                    ? Icon(
                        LucideIcons.check,
                        color: KhatwaTokens.of(context).pri,
                      )
                    : FilledButton(
                        onPressed: _openBackgroundSettings,
                        child: const Text('فتح الإعدادات'),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
