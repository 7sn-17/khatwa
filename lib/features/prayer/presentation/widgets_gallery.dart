import 'dart:async';
import 'dart:convert';

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/widget_snapshot.dart';
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The widgets gallery: choose a design and size, tune the circle/accent
/// colour and — for card designs — the background, edit a specific placed
/// widget without touching the others, and pin a new one.
class PrayerWidgetGalleryScreen extends StatefulWidget {
  const PrayerWidgetGalleryScreen({required this.controller, super.key});
  final PrayerController controller;

  @override
  State<PrayerWidgetGalleryScreen> createState() =>
      _PrayerWidgetGalleryScreenState();
}

class _PrayerWidgetGalleryScreenState extends State<PrayerWidgetGalleryScreen> {
  PrayerWidgetConfig _config = const PrayerWidgetConfig();
  List<Map<String, Object?>> _instances = const [];
  int? _editingWidgetId;
  bool _loaded = false;
  bool _pinning = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  PrayerWidgetConfig _fallbackConfig() {
    final t = KhatwaTokens.of(context);
    return PrayerWidgetConfig(
      ringColor: t.pri.toARGB32(),
      backgroundColor: t.card.toARGB32(),
    );
  }

  PrayerWidgetConfig? _parseConfig(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      return PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } on Object {
      return null;
    }
  }

  PrayerWidgetFamily? _familyFromKey(Object? key) {
    for (final f in PrayerWidgetFamily.values) {
      if (f.key == key) return f;
    }
    return null;
  }

  PrayerWidgetSize? _sizeFromKey(Object? key) {
    for (final s in PrayerWidgetSize.values) {
      if (s.key == key) return s;
    }
    return null;
  }

  Future<void> _load() async {
    final saved = await PrayerWidgetService.loadSavedConfig();
    var instances = const <Map<String, Object?>>[];
    try {
      instances = await PrayerDevice.widgetInstances();
    } on Object {
      instances = const <Map<String, Object?>>[];
    }
    if (!mounted) return;
    var config = saved;
    int? editing;
    if (instances.isNotEmpty) {
      final first = instances.first;
      final parsed = _parseConfig(first['config']);
      editing = (first['id'] as num?)?.toInt();
      config = (parsed ?? saved ?? _fallbackConfig()).copyWith(
        family:
            _familyFromKey(first['family']) ??
            parsed?.family ??
            saved?.family ??
            PrayerWidgetFamily.circular,
        size:
            _sizeFromKey(first['size']) ??
            parsed?.size ??
            saved?.size ??
            PrayerWidgetSize.medium,
      );
    }
    setState(() {
      _instances = instances;
      _editingWidgetId = editing;
      _config = config ?? _fallbackConfig();
      _loaded = true;
    });
  }

  void _selectInstance(Map<String, Object?> instance) {
    final id = (instance['id'] as num?)?.toInt();
    if (id == null) return;
    final parsed = _parseConfig(instance['config']);
    final family = _familyFromKey(instance['family']) ?? _config.family;
    final size = _sizeFromKey(instance['size']) ?? _config.size;
    setState(() {
      _editingWidgetId = id;
      _config = (parsed ?? _config).copyWith(family: family, size: size);
    });
  }

  Future<void> _change(PrayerWidgetConfig next, {bool persist = true}) async {
    setState(() => _config = next);
    if (!persist) return;
    final editingId = _editingWidgetId;
    if (editingId != null) {
      await PrayerWidgetService.saveConfigForWidget(editingId, next);
    } else {
      await PrayerWidgetService.saveConfig(next);
    }
  }

  Future<void> _chooseFamily(PrayerWidgetFamily family) async {
    if (_editingWidgetId != null && family != _config.family) {
      // Choosing another design starts a new pin instead of mutating the
      // placed widget's family/size.
      _editingWidgetId = null;
    }
    await _change(_config.copyWith(family: family));
  }

  Future<void> _chooseSize(PrayerWidgetSize size) async {
    if (_editingWidgetId != null && size != _config.size) {
      _editingWidgetId = null;
    }
    await _change(_config.copyWith(size: size));
  }

  Future<void> _pin() async {
    if (_pinning) return;
    setState(() => _pinning = true);
    try {
      await PrayerWidgetService.saveConfig(_config);
      final supported = await PrayerDevice.isPinWidgetSupported();
      if (!mounted) return;
      if (!supported) {
        await showKhatwaDialog<void>(
          context,
          builder: (dialogContext) => KhatwaDialogCard(
            icon: LucideIcons.info,
            title: 'شاشتك لا تدعم التثبيت المباشر',
            subtitle:
                'افتح الشاشة الرئيسية مطولاً، اختر «الأدوات» أو «الودجات»، '
                'ثم ابحث عن «خطوة» وأضف التصميم الذي اخترته.',
            child: KhatwaDialogBody(
              child: KhatwaButton(
                label: 'حسناً',
                expand: true,
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ),
        );
        return;
      }
      final pinned = await PrayerDevice.requestPinWidget(
        _config.family.key,
        _config.size.key,
        configJson: jsonEncode(_config.toJson()),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            pinned
                ? 'اختر مكان الأداة على شاشتك الرئيسية.'
                : 'تعذّر فتح نافذة التثبيت — أضف الأداة من قائمة الأدوات.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _pinning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final c = widget.controller;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowRight),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'أدوات الصلاة',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          if (!_loaded) {
            return Center(child: KhatwaSpinner(color: tok.pri));
          }
          final ring = Color(_config.ringColor);
          final isCircle = _config.family == PrayerWidgetFamily.circular;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
            children: [
              Text(
                'اختر شكلاً وحجماً وألواناً، وشاهد المعاينة الحية، ثم ثبّتها '
                'على شاشتك الرئيسية. تتحدّث المواقيت تلقائياً عند دخول الوقت '
                'وعند تغيير الموقع أو طريقة الحساب.',
                style: TextStyle(fontSize: 13, color: tok.muted),
              ),
              const SizedBox(height: 14),
              if (_instances.isNotEmpty) ...[
                const _SectionLabel('الأدوات المثبتة'),
                const SizedBox(height: 4),
                Text(
                  'اختر أداة مثبتة لتعديل ألوانها؛ التغيير يخصها وحدها ولا '
                  'يغيّر بقية الأدوات.',
                  style: TextStyle(fontSize: 12, color: tok.muted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final instance in _instances)
                      Builder(
                        builder: (context) {
                          final id = (instance['id'] as num?)?.toInt();
                          final family =
                              _familyFromKey(instance['family']) ??
                              PrayerWidgetFamily.circular;
                          final size =
                              _sizeFromKey(instance['size']) ??
                              PrayerWidgetSize.medium;
                          return ChoiceChip(
                            key: ValueKey('widget_instance_$id'),
                            label: Text('${family.arabic} · ${size.arabic}'),
                            selected: _editingWidgetId == id,
                            onSelected: (_) => _selectInstance(instance),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              _PreviewCard(controller: c, config: _config),
              const SizedBox(height: 18),
              const _SectionLabel('التصميم'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final family in PrayerWidgetFamily.values)
                    ChoiceChip(
                      key: ValueKey('widget_family_${family.key}'),
                      label: Text(family.arabic),
                      selected: _config.family == family,
                      onSelected: (_) => unawaited(_chooseFamily(family)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const _SectionLabel('الحجم'),
              const SizedBox(height: 8),
              SegmentedButton<PrayerWidgetSize>(
                segments: [
                  for (final size in PrayerWidgetSize.values)
                    ButtonSegment(value: size, label: Text(size.arabic)),
                ],
                selected: {_config.size},
                showSelectedIcon: false,
                onSelectionChanged: (v) => unawaited(_chooseSize(v.first)),
              ),
              const SizedBox(height: 16),
              _SectionLabel(
                isCircle ? 'لون الدائرة والتمييز' : 'لون الحلقة والتمييز',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _ColorDot(
                    key: const ValueKey('ring_color_primary'),
                    color: tok.pri,
                    selected: _config.ringColor == tok.pri.toARGB32(),
                    onTap: () => unawaited(
                      _change(_config.copyWith(ringColor: tok.pri.toARGB32())),
                    ),
                  ),
                  _ColorDot(
                    key: const ValueKey('ring_color_gold'),
                    color: tok.gold,
                    selected: _config.ringColor == tok.gold.toARGB32(),
                    onTap: () => unawaited(
                      _change(_config.copyWith(ringColor: tok.gold.toARGB32())),
                    ),
                  ),
                  _ColorDot(
                    key: const ValueKey('ring_color_blue'),
                    color: tok.sicBlueFg,
                    selected: _config.ringColor == tok.sicBlueFg.toARGB32(),
                    onTap: () => unawaited(
                      _change(
                        _config.copyWith(ringColor: tok.sicBlueFg.toARGB32()),
                      ),
                    ),
                  ),
                  _ColorDot(
                    key: const ValueKey('ring_color_rose'),
                    color: tok.danger,
                    selected: _config.ringColor == tok.danger.toARGB32(),
                    onTap: () => unawaited(
                      _change(
                        _config.copyWith(ringColor: tok.danger.toARGB32()),
                      ),
                    ),
                  ),
                ],
              ),
              if (!isCircle) ...[
                const SizedBox(height: 16),
                const _SectionLabel('لون الخلفية'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _ColorDot(
                      key: const ValueKey('bg_color_card'),
                      color: tok.card,
                      selected: _config.backgroundColor == tok.card.toARGB32(),
                      onTap: () => unawaited(
                        _change(
                          _config.copyWith(
                            backgroundColor: tok.card.toARGB32(),
                          ),
                        ),
                      ),
                    ),
                    _ColorDot(
                      key: const ValueKey('bg_color_soft'),
                      color: tok.soft,
                      selected: _config.backgroundColor == tok.soft.toARGB32(),
                      onTap: () => unawaited(
                        _change(
                          _config.copyWith(
                            backgroundColor: tok.soft.toARGB32(),
                          ),
                        ),
                      ),
                    ),
                    _ColorDot(
                      key: const ValueKey('bg_color_emerald'),
                      color: tok.hero,
                      selected: _config.backgroundColor == tok.hero.toARGB32(),
                      onTap: () => unawaited(
                        _change(
                          _config.copyWith(
                            backgroundColor: tok.hero.toARGB32(),
                          ),
                        ),
                      ),
                    ),
                    _ColorDot(
                      key: const ValueKey('bg_color_gold'),
                      color: tok.goldSoft,
                      selected:
                          _config.backgroundColor == tok.goldSoft.toARGB32(),
                      onTap: () => unawaited(
                        _change(
                          _config.copyWith(
                            backgroundColor: tok.goldSoft.toARGB32(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const _SectionLabel('الشفافية'),
                    const Spacer(),
                    Text(
                      '${(_config.opacity * 100).round()}%',
                      style: TextStyle(
                        color: tok.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Slider(
                  key: const ValueKey('widget_opacity'),
                  value: _config.opacity,
                  min: 0.35,
                  max: 1,
                  divisions: 13,
                  label: '${(_config.opacity * 100).round()}%',
                  onChanged: (v) => unawaited(
                    _change(_config.copyWith(opacity: v), persist: false),
                  ),
                  onChangeEnd: (v) =>
                      unawaited(_change(_config.copyWith(opacity: v))),
                ),
              ] else ...[
                const SizedBox(height: 10),
                Text(
                  'الدائرة شفافة بالكامل: لا خلفية ولا بطاقة — يظهر شكل '
                  'الدائرة فقط على الشاشة الرئيسية، وجميع المعلومات داخلها.',
                  style: TextStyle(fontSize: 12, color: tok.muted),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('pin_widget_button'),
                onPressed: _pinning ? null : _pin,
                icon: _pinning
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.plus, size: 19),
                label: const Text('تثبيت الأداة على الشاشة الرئيسية'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: ring,
                  foregroundColor: _isLight(ring)
                      ? KhatwaTokens.dark.bg
                      : KhatwaTokens.light.card,
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                isCircle
                    ? 'معاينة الدائرة مطابقة لما سيظهر على الشاشة الرئيسية، '
                          'واللون يُحفظ لكل أداة على حدة.'
                    : 'ألوان الخلفية والشفافية تنطبق على الأداة، والمعاينة '
                          'مطابقة لما سيظهر على الشاشة الرئيسية؛ واللون '
                          'يُحفظ لكل أداة على حدة.',
                style: TextStyle(fontSize: 12, color: tok.muted),
              ),
            ],
          );
        },
      ),
    );
  }

  static bool _isLight(Color c) => c.computeLuminance() > 0.5;
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? tok.ink : tok.line,
            width: selected ? 3 : 1,
          ),
        ),
        child: selected
            ? Icon(
                LucideIcons.check,
                size: 18,
                color: color.computeLuminance() > 0.5
                    ? KhatwaTokens.dark.bg
                    : KhatwaTokens.light.card,
              )
            : null,
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.controller, required this.config});
  final PrayerController controller;
  final PrayerWidgetConfig config;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final now = controller.now;
    final times = controller.today;
    Prayer? active;
    for (final p in obligatoryPrayers) {
      if (!times[p].isAfter(now)) active = p;
    }
    final next = controller.next;
    final iqamaMinutes = active == null
        ? 0
        : controller.iqamaMinutesFor(active);
    final iqamaAt = active == null || iqamaMinutes <= 0
        ? null
        : times[active].add(Duration(minutes: iqamaMinutes));
    final iqamaPhase =
        active != null &&
        iqamaAt != null &&
        now.isBefore(iqamaAt) &&
        !now.isBefore(times[active]);
    final target = iqamaPhase ? iqamaAt : next.time;
    final displayPrayer = iqamaPhase ? active : next.prayer;
    final displayTime = iqamaPhase ? times[active] : next.time;
    final countdown = target.difference(now);
    final ring = Color(config.ringColor);
    final bg = Color(config.backgroundColor);
    final darkBg = bg.computeLuminance() < 0.35;
    final fg = darkBg ? KhatwaTokens.dark.ink : KhatwaTokens.light.ink;
    final muted = darkBg ? KhatwaTokens.dark.muted : KhatwaTokens.light.muted;
    final progress = iqamaPhase
        ? (now.difference(times[active]).inMilliseconds /
                  Duration(minutes: iqamaMinutes).inMilliseconds)
              .clamp(0.0, 1.0)
        : _periodProgress(now, times, active, next);
    final countdownLabel = iqamaPhase ? 'الإقامة بعد' : 'بعد';

    if (config.family == PrayerWidgetFamily.circular) {
      final side = switch (config.size) {
        PrayerWidgetSize.small => 120.0,
        PrayerWidgetSize.medium => 160.0,
        PrayerWidgetSize.large => 220.0,
      };
      return Center(
        child: SizedBox(
          width: side,
          height: side,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _WidgetDialPainter(color: ring, progress: progress),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(side * 0.135),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          countdownLabel,
                          style: TextStyle(
                            fontSize: side * 0.072,
                            color: tok.muted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        SizedBox(width: side * 0.015),
                        Text(
                          formatCountdown(countdown),
                          style: TextStyle(
                            fontSize: side * 0.082,
                            fontWeight: FontWeight.w700,
                            color: tok.ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              displayPrayer.arabic,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Amiri',
                                fontSize: side * 0.125,
                                fontWeight: FontWeight.w700,
                                color: tok.ink,
                              ),
                            ),
                            Text(
                              formatTimeAr(displayTime),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: side * 0.155,
                                fontWeight: FontWeight.w800,
                                color: ring,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final size = switch (config.size) {
      PrayerWidgetSize.small => const Size(130, 130),
      PrayerWidgetSize.medium => const Size(210, 145),
      PrayerWidgetSize.large => const Size(290, 185),
    };

    final Widget content;
    if (config.family == PrayerWidgetFamily.minimal) {
      final small = config.size == PrayerWidgetSize.small;
      final large = config.size == PrayerWidgetSize.large;
      content = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            controller.settings.locationLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: small ? 8.5 : (large ? 11 : 10),
              color: muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: small ? 1 : 2),
          Text(
            'الصلاة القادمة',
            style: TextStyle(
              fontSize: small ? 8 : (large ? 10.5 : 9.5),
              color: ring,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: small ? 1 : 2),
          Text(
            displayPrayer.arabic,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Amiri',
              fontSize: small ? 15 : (large ? 23 : 18),
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
          Text(
            formatTimeAr(displayTime),
            maxLines: 1,
            style: TextStyle(
              fontSize: small ? 20 : (large ? 34 : 26),
              fontWeight: FontWeight.w800,
              color: ring,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          SizedBox(height: small ? 2 : 3),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  countdownLabel,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: small ? 8 : (large ? 10.5 : 9.5),
                    color: muted,
                  ),
                ),
              ),
              SizedBox(width: small ? 3 : 4),
              Text(
                formatCountdown(countdown),
                maxLines: 1,
                style: TextStyle(
                  fontSize: small ? 8.5 : (large ? 11 : 10),
                  fontWeight: FontWeight.w700,
                  color: fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          SizedBox(height: small ? 4 : 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: small ? 3 : (large ? 5 : 4),
              backgroundColor: ring.withValues(alpha: 0.16),
              valueColor: AlwaysStoppedAnimation(ring),
            ),
          ),
        ],
      );
    } else {
      final rows = [
        for (final p in obligatoryPrayers)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 2),
            color: p == (iqamaPhase ? active : next.prayer)
                ? ring.withValues(alpha: 0.10)
                : Colors.transparent,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    p.arabic,
                    style: TextStyle(
                      fontFamily: 'Amiri',
                      fontWeight: FontWeight.w700,
                      color: p == (iqamaPhase ? active : next.prayer)
                          ? ring
                          : fg,
                      fontSize: config.size == PrayerWidgetSize.small ? 10 : 13,
                    ),
                  ),
                ),
                Text(
                  formatTimeAr(times[p]),
                  style: TextStyle(
                    fontSize: config.size == PrayerWidgetSize.small ? 10 : 13,
                    fontWeight: FontWeight.w700,
                    color: p == (iqamaPhase ? active : next.prayer) ? ring : fg,
                  ),
                ),
              ],
            ),
          ),
      ];
      final grid = config.family != PrayerWidgetFamily.list;
      final Widget body = grid
          ? Column(
              children: [
                for (var i = 0; i < obligatoryPrayers.length; i += 2)
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(child: rows[i]),
                        if (i + 1 < rows.length)
                          Expanded(child: rows[i + 1])
                        else
                          const Expanded(child: SizedBox()),
                      ],
                    ),
                  ),
              ],
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: rows,
            );
      content = Column(
        children: [
          Text(
            controller.settings.locationLabel,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              color: muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Expanded(child: body),
          Text(
            '$countdownLabel ${formatCountdown(countdown)}',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
    }

    return Center(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: size.width,
        height: size.height,
        decoration: BoxDecoration(
          color: bg.withValues(alpha: config.opacity),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: tok.line),
          boxShadow: [
            BoxShadow(
              color: tok.shadow,
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (config.family == PrayerWidgetFamily.gridImage)
                Opacity(
                  opacity: 0.42,
                  child: Image.asset(
                    controller.heroAsset,
                    fit: BoxFit.cover,
                    cacheWidth: 600,
                  ),
                ),
              Padding(
                padding: EdgeInsets.all(
                  config.size == PrayerWidgetSize.small ? 8 : 12,
                ),
                child: content,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static double _periodProgress(
    DateTime now,
    PrayerTimes times,
    Prayer? active,
    ({Prayer prayer, DateTime time, DateTime periodStart}) next,
  ) {
    final start = active == null ? next.periodStart : times[active];
    final total = next.time.difference(start).inSeconds;
    if (total <= 0) return 0;
    return (now.difference(start).inSeconds / total).clamp(0.0, 1.0);
  }
}

class _WidgetDialPainter extends CustomPainter {
  const _WidgetDialPainter({required this.color, required this.progress});
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 5;
    final stroke = size.shortestSide * 0.045;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.22);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas
      ..drawCircle(centre, radius, track)
      ..drawArc(
        Rect.fromCircle(center: centre, radius: radius),
        -1.5708,
        6.2832 * progress.clamp(0.0, 1.0),
        false,
        arc,
      );
  }

  @override
  bool shouldRepaint(covariant _WidgetDialPainter old) =>
      old.color != color || old.progress != progress;
}
