import 'dart:async';

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/adhan_plan.dart'
    show prayerMinutesLabel;
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/cities.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/presentation/prayer_entry_theme.dart';
import 'package:khatwa/features/prayer/presentation/prayer_screen.dart'
    show prayerIcon;
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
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
                'تنبيهات الصلاة',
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

  /// The app-determined iqama offsets, e.g.
  /// «الفجر 20د · الظهر 15د · العصر 15د · المغرب 10د · العشاء 15د».
  String _iqamaSummary(PrayerSettings s) {
    final offsets = [
      for (final p in obligatoryPrayers) '${p.arabic} ${s.iqamaMinutesFor(p)}د',
    ].join(' · ');
    return s.iqamaAlertsEnabled ? offsets : '$offsets · التنبيهات متوقفة';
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
// Prayer notifications (regular notification tone only)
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
        return _scaffold(
          context,
          'تنبيهات الصلاة',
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
/// can grant and re-check without losing the notification settings behind a
/// push.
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
                'تنبيه قبل الصلاة',
                s.preAdhanReminderMinutes,
                (v) => c.update((s) => s.preAdhanReminderMinutes = v),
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

/// Read-only: iqama offsets are determined by the app, not the member, so
/// this screen only shows today's iqama time for each prayer.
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
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: SwitchListTile(
                key: const ValueKey('iqama_alerts_switch'),
                secondary: const Icon(LucideIcons.bellRing, size: 21),
                title: const Text(
                  'تنبيهات الإقامة',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('إشعار عند دخول وقت الإقامة'),
                value: c.settings.iqamaAlertsEnabled,
                onChanged: (v) => unawaited(c.setIqamaAlertsEnabled(v)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
              child: Text(
                'مواعيد الإقامة محدّدة في التطبيق بعد دخول وقت كل صلاة، '
                'وتظهر في أدوات الشاشة الرئيسية.',
                style: TextStyle(fontSize: 13, color: tok.muted),
              ),
            ),
            for (final p in obligatoryPrayers)
              Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: ListTile(
                  leading: Icon(prayerIcon(p), size: 21),
                  title: Text(
                    'إقامة ${p.arabic}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'بعد الأذان بـ${prayerMinutesLabel(c.iqamaMinutesFor(p))}',
                  ),
                  trailing: Text(
                    formatTimeAr(c.iqamaTimeFor(p)!),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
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
