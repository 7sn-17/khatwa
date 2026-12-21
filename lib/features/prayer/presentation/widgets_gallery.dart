import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/widget_snapshot.dart';
import 'package:khatwa/features/prayer/presentation/widget_preview.dart';
import 'package:khatwa/features/prayer/presentation/widget_surface.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The widgets gallery in two steps: a visual grid of the nine designs,
/// each shown as a true preview on a dark wallpaper, then one customisation
/// screen (live preview, background choice, base and per-element colours with
/// full colour wheel, iqama toggle, one save/add button). A placed widget
/// opens the same customisation for itself only and updates immediately.
class PrayerWidgetGalleryScreen extends StatefulWidget {
  const PrayerWidgetGalleryScreen({required this.controller, super.key});
  final PrayerController controller;

  @override
  State<PrayerWidgetGalleryScreen> createState() =>
      _PrayerWidgetGalleryScreenState();
}

class _PrayerWidgetGalleryScreenState extends State<PrayerWidgetGalleryScreen> {
  PrayerWidgetConfig _config = PrayerWidgetConfig.defaultsFor(
    PrayerWidgetFamily.circular,
  );
  List<Map<String, Object?>> _instances = const [];
  int? _editingWidgetId;
  bool _loaded = false;
  String? _hijriLabel;
  bool _saving = false;
  Timer? _liveTimer;

  /// 0 = design gallery, 1 = customisation.
  int _step = 0;

  /// Which per-element palette is expanded; only one at a time.
  String? _expandedElement;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    final pending = _liveTimer;
    _liveTimer = null;
    pending?.cancel();
    final id = _editingWidgetId;
    if (pending != null && id != null) {
      unawaited(PrayerWidgetService.saveConfigForWidget(id, _config));
    }
    super.dispose();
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

  Future<void> _load() async {
    final saved = await PrayerWidgetService.loadSavedConfig();
    if (!mounted) return;
    setState(() {
      if (saved != null) _config = saved;
      _loaded = true;
    });
    unawaited(_refreshInstances());
    // Umm al-Qura from the native calendar — the same source the placed
    // widgets draw, so previews never disagree with the home screen.
    final hijri = await PrayerDevice.hijriLabel();
    if (!mounted || hijri == null) return;
    setState(() => _hijriLabel = hijri);
  }

  Future<void> _refreshInstances() async {
    List<Map<String, Object?>> instances;
    try {
      instances = await PrayerDevice.widgetInstances();
    } on Object {
      return;
    }
    if (!mounted) return;
    setState(() => _instances = instances);
  }

  /// Step 1 → step 2 for a fresh widget. Colours the member already chose
  /// carry over; each design brings its own fixed surface.
  void _chooseDesign(PrayerWidgetFamily family) {
    setState(() {
      if (_editingWidgetId != null && family != _config.family) {
        _editingWidgetId = null;
      }
      if (_editingWidgetId == null) {
        _config = _config
            .copyWith(family: family)
            .withBackground(PrayerWidgetConfig.defaultBackgroundFor(family));
      }
      _expandedElement = null;
      _step = 1;
    });
  }

  /// Step 1 → step 2 for one placed widget; saving touches it alone.
  void _customiseInstance(Map<String, Object?> instance) {
    final id = (instance['id'] as num?)?.toInt();
    if (id == null) return;
    final family =
        _familyFromKey(instance['family']) ?? PrayerWidgetFamily.circular;
    final parsed = _parseConfig(instance['config']);
    setState(() {
      _editingWidgetId = id;
      _config = (parsed ?? PrayerWidgetConfig.defaultsFor(family)).copyWith(
        family: family,
      );
      _expandedElement = null;
      _step = 1;
    });
  }

  void _update(PrayerWidgetConfig next, {bool live = false}) {
    setState(() => _config = next);
    final id = _editingWidgetId;
    if (id == null) return;
    if (live) {
      _liveTimer?.cancel();
      _liveTimer = Timer(const Duration(milliseconds: 140), () {
        _liveTimer = null;
        if (mounted) {
          unawaited(PrayerWidgetService.saveConfigForWidget(id, next));
        }
      });
    } else {
      _liveTimer?.cancel();
      _liveTimer = null;
      unawaited(PrayerWidgetService.saveConfigForWidget(id, next));
    }
  }

  void _flushPendingLive() {
    final pending = _liveTimer;
    if (pending == null) return;
    pending.cancel();
    _liveTimer = null;
    final id = _editingWidgetId;
    if (id != null) {
      unawaited(PrayerWidgetService.saveConfigForWidget(id, _config));
    }
  }

  Future<void> _pickElementColor(_Element element, int initial) async {
    final chosen = await showKhatwaDialog<int>(
      context,
      builder: (_) => _PrayerColorPickerDialog(
        initial: initial,
        onPreview: (argb) => _update(element.write(_config, argb), live: true),
      ),
    );
    if (!mounted) return;
    _update(element.write(_config, chosen ?? initial));
  }

  Future<void> _pickBaseColor(int initial) async {
    final chosen = await showKhatwaDialog<int>(
      context,
      builder: (_) => _PrayerColorPickerDialog(
        initial: initial,
        onPreview: (argb) => _update(_config.withBaseColor(argb), live: true),
      ),
    );
    if (!mounted) return;
    _update(_config.withBaseColor(chosen ?? initial));
  }

  Future<void> _save() async {
    if (_saving) return;
    _liveTimer?.cancel();
    _liveTimer = null;
    final editingId = _editingWidgetId;
    if (editingId != null) {
      setState(() => _saving = true);
      try {
        final ok = await PrayerWidgetService.saveConfigForWidget(
          editingId,
          _config,
        );
        if (!mounted) return;
        KhatwaToast.show(
          context,
          title: ok ? 'حُفظت تغييرات الأداة.' : 'تعذّر حفظ التغييرات.',
          type: ok ? ToastType.success : ToastType.error,
        );
        if (ok) setState(() => _step = 0);
        unawaited(_refreshInstances());
      } finally {
        if (mounted) setState(() => _saving = false);
      }
      return;
    }
    await _pin();
  }

  Future<void> _pin() async {
    setState(() => _saving = true);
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
        configJson: jsonEncode(_config.toJson()),
      );
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: pinned
            ? 'اختر مكان الأداة على شاشتك الرئيسية.'
            : 'تعذّر فتح نافذة التثبيت — أضف الأداة من قائمة الأدوات.',
        type: pinned ? ToastType.info : ToastType.error,
        icon: pinned ? LucideIcons.layoutGrid : null,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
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
          onPressed: () {
            if (_step == 1) {
              _flushPendingLive();
              setState(() => _step = 0);
            } else {
              Navigator.of(context).maybePop();
            }
          },
        ),
        title: Text(
          _step == 0 ? 'أدوات الصلاة' : _config.family.arabic,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          if (!_loaded) {
            return Center(child: KhatwaSpinner(color: tok.pri));
          }
          return _step == 0 ? _galleryStep(context) : _customiseStep(context);
        },
      ),
    );
  }

  // --- Step 1: the visual gallery -------------------------------------------

  Widget _galleryStep(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return ListView(
      key: const ValueKey('widget_gallery_list'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 34),
      children: [
        Text(
          'اختر تصميماً، وسيُضاف إلى شاشتك الرئيسية',
          style: TextStyle(fontSize: 13, height: 1.5, color: tok.muted),
        ),
        if (_instances.isNotEmpty) ...[
          const SizedBox(height: 18),
          const _SectionLabel('الأدوات المثبتة'),
          const SizedBox(height: 8),
          for (final instance in _instances) ...[
            _PlacedWidgetRow(
              instance: instance,
              family:
                  _familyFromKey(instance['family']) ??
                  PrayerWidgetFamily.circular,
              onTap: () => _customiseInstance(instance),
            ),
            const SizedBox(height: 8),
          ],
        ],
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            const columns = 2;
            // Wallpaper stage + two name lines + size line, scaled with the
            // system font so nothing truncates or overflows.
            final extent = 178 + 55 * scale.clamp(1.0, 1.8);
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: PrayerWidgetFamily.values.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                mainAxisExtent: extent,
              ),
              itemBuilder: (context, index) {
                final family = PrayerWidgetFamily.values[index];
                return _DesignCard(
                  hijriLabel: _hijriLabel,
                  controller: widget.controller,
                  family: family,
                  selected:
                      _editingWidgetId == null && _config.family == family,
                  onTap: () => _chooseDesign(family),
                );
              },
            );
          },
        ),
      ],
    );
  }

  // --- Step 2: one short customisation screen -------------------------------

  Widget _customiseStep(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final family = _config.family;
    final onPri = tok.pri.computeLuminance() > 0.5
        ? KhatwaTokens.dark.bg
        : KhatwaTokens.light.card;
    return ListView(
      key: const ValueKey('widget_customise_list'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 34),
      children: [
        Text(
          'خصّصها كما تريد، والمعاينة تتحدّث فوراً',
          style: TextStyle(fontSize: 13, height: 1.5, color: tok.muted),
        ),
        const SizedBox(height: 12),
        _WallpaperStage(
          child: _FittedPreview(
            controller: widget.controller,
            config: _config,
            maxHeight: 240,
            hijriLabel: _hijriLabel,
          ),
        ),
        const SizedBox(height: 20),
        _ContentScaleControl(
          keepsRing:
              family == PrayerWidgetFamily.circular ||
              family == PrayerWidgetFamily.timeDate,
          percent: _config.contentScalePercent,
          onChanged: (percent) => _update(
            _config.copyWith(contentScale: percent / 100),
            live: true,
          ),
          onChangeEnd: (percent) =>
              _update(_config.copyWith(contentScale: percent / 100)),
          onStep: (delta) => _update(
            _config.copyWith(
              contentScale: (_config.contentScalePercent + delta) / 100,
            ),
          ),
          onReset: () => _update(
            _config.copyWith(contentScale: kPrayerWidgetContentScaleDefault),
          ),
        ),
        if (family != PrayerWidgetFamily.gridImage) ...[
          const SizedBox(height: 20),
          const _SectionLabel('الخلفية'),
          const SizedBox(height: 10),
          _SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final background in kPrayerWidgetBackgrounds)
                      _BackgroundChoice(
                        key: ValueKey('background_${background.key}'),
                        background: background,
                        selected: _config.background == background,
                        onTap: () =>
                            _update(_config.withBackground(background)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _config.background.hint,
                  style: TextStyle(fontSize: 12, height: 1.4, color: tok.muted),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        const _SectionLabel('اللون الأساسي'),
        const SizedBox(height: 10),
        _SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (var i = 0; i < _baseColors.length; i++)
                    _ColorDot(
                      key: ValueKey('base_color_$i'),
                      color: Color(_baseColors[i]),
                      selected: _config.elementColors.every(
                        (c) => c == _baseColors[i],
                      ),
                      onTap: () =>
                          _update(_config.withBaseColor(_baseColors[i])),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _ColorWheelButton(
                key: const ValueKey('base_color_wheel'),
                color: Color(_config.ringColor),
                onTap: () => _pickBaseColor(_config.ringColor),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const _SectionLabel('لون كل عنصر على حدة'),
        const SizedBox(height: 10),
        _SectionCard(
          child: Column(
            children: [
              for (final element in _elementsFor(family)) ...[
                _ElementColorRow(
                  element: element,
                  value: element.read(_config),
                  expanded: _expandedElement == element.keyPrefix,
                  onToggle: () => setState(
                    () =>
                        _expandedElement = _expandedElement == element.keyPrefix
                        ? null
                        : element.keyPrefix,
                  ),
                  onPick: (argb) => _update(element.write(_config, argb)),
                  onWheel: () =>
                      _pickElementColor(element, element.read(_config)),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        const _SectionLabel('الإقامة'),
        const SizedBox(height: 10),
        _SettingRow(
          label: 'إظهار عدّاد الإقامة',
          sub: 'تُحسب مدة الإقامة من إعدادات الصلاة في التطبيق.',
          trailing: Switch(
            key: const ValueKey('widget_show_iqama'),
            value: _config.showIqama,
            onChanged: (v) => _update(_config.copyWith(showIqama: v)),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          key: const ValueKey('pin_widget_button'),
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(LucideIcons.plus, size: 19),
          label: Text(
            _editingWidgetId != null
                ? 'حفظ التغييرات'
                : 'حفظ وإضافة إلى الشاشة',
          ),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: tok.pri,
            foregroundColor: onPri,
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
          'كل أداة مثبتة على شاشتك تحفظ ألوانها وإعداداتها وحدها — '
          'تغيير واحدة لا يمسّ البقية.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, height: 1.45, color: tok.muted),
        ),
      ],
    );
  }
}

/// Base colours: white (the default), black, Khatwa emerald and gold, then
/// the rest of the curated palette.
const List<int> _baseColors = [
  0xFFFFFFFF,
  0xFF000000,
  0xFF0E5A4F,
  0xFFC08A2E,
  0xFFF4EFE4,
  0xFFD8C3A5,
  0xFFD98C9B,
  0xFF9CB4A3,
  0xFF2B7A78,
  0xFF6BA3C9,
  0xFF5B6BB5,
  0xFF8E6C9E,
  0xFFC77B58,
  0xFF3B4252,
];

class _Element {
  const _Element(this.keyPrefix, this.label, this.read, this.write);
  final String keyPrefix;
  final String label;
  final int Function(PrayerWidgetConfig) read;
  final PrayerWidgetConfig Function(PrayerWidgetConfig, int) write;
}

List<_Element> _elementsFor(PrayerWidgetFamily family) {
  if (family == PrayerWidgetFamily.timeDate) {
    return [
      _Element(
        'ring',
        'القوس',
        (c) => c.ringColor,
        (c, v) => c.copyWith(ringColor: v),
      ),
      _Element(
        'date',
        'التاريخ',
        (c) => c.dateColor,
        (c, v) => c.copyWith(dateColor: v),
      ),
      _Element(
        'clock',
        'الساعة',
        (c) => c.clockColor,
        (c, v) => c.copyWith(clockColor: v),
      ),
      _Element(
        'prayer_line',
        'سطر الصلاة',
        (c) => c.prayerLineColor,
        (c, v) => c.copyWith(prayerLineColor: v),
      ),
      _Element(
        'remaining',
        'الوقت المتبقي',
        (c) => c.remainingColor,
        (c, v) => c.copyWith(remainingColor: v),
      ),
    ];
  }
  return [
    _Element(
      'ring',
      family == PrayerWidgetFamily.circular ? 'الحلقة' : 'الحلقة / التمييز',
      (c) => c.ringColor,
      (c, v) => c.copyWith(ringColor: v),
    ),
    _Element(
      'countdown',
      'العدّاد',
      (c) => c.countdownColor,
      (c, v) => c.copyWith(countdownColor: v),
    ),
    _Element(
      'name',
      'اسم الصلاة',
      (c) => c.nameColor,
      (c, v) => c.copyWith(nameColor: v),
    ),
    _Element(
      'time',
      'الوقت',
      (c) => c.timeColor,
      (c, v) => c.copyWith(timeColor: v),
    ),
    // The circle and the minimal design have no title/location line.
    if (family != PrayerWidgetFamily.circular &&
        family != PrayerWidgetFamily.minimal)
      _Element(
        'title',
        'العنوان والموقع',
        (c) => c.titleColor,
        (c, v) => c.copyWith(titleColor: v),
      ),
  ];
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    return Row(
      children: [
        Container(
          width: 4,
          height: 18,
          decoration: BoxDecoration(
            color: tok.pri,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }
}

/// One grouped card holding a customisation section, so the screen reads
/// as a few calm groups instead of a long stack of separate boxes.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tok.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tok.line),
      ),
      child: child,
    );
  }
}

/// Per-instance inner-content size: a dedicated 70–160% instrument card with
/// a live percentage, inset slider, endpoint labels, −10 / 100 / +10 quick
/// steps and a clear note about what changes. Arabic RTL, large-font safe.
/// For the two circular designs ([keepsRing]) the ring is explicitly protected
/// and only the content inside it is scaled.
class _ContentScaleControl extends StatelessWidget {
  const _ContentScaleControl({
    required this.percent,
    required this.keepsRing,
    required this.onChanged,
    required this.onChangeEnd,
    required this.onStep,
    required this.onReset,
  });

  final int percent;
  final bool keepsRing;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;
  final ValueChanged<int> onStep;
  final VoidCallback onReset;

  static const int _min = 70;
  static const int _max = 160;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final clamped = percent.clamp(_min, _max);
    final onPri = tok.pri.computeLuminance() > 0.5
        ? KhatwaTokens.dark.bg
        : KhatwaTokens.light.card;
    final stepStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(72, 46),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      foregroundColor: tok.pri,
      disabledForegroundColor: tok.muted.withValues(alpha: 0.45),
      backgroundColor: tok.bg.withValues(alpha: 0.55),
      disabledBackgroundColor: tok.bg.withValues(alpha: 0.28),
      side: BorderSide(color: tok.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: tok.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tok.pri.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: tok.shadowSoft,
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: tok.soft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  LucideIcons.slidersHorizontal,
                  size: 20,
                  color: tok.pri,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'حجم المحتوى',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        height: 1.3,
                        color: tok.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'داخل الأداة فقط',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: tok.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: tok.soft,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: tok.pri.withValues(alpha: 0.18)),
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '$clamped%',
                    key: const ValueKey('content_scale_percent'),
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      height: 1.05,
                      color: tok.pri,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 5),
            decoration: BoxDecoration(
              color: tok.bg.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: tok.line.withValues(alpha: 0.72)),
            ),
            child: Column(
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 6,
                    activeTrackColor: tok.pri,
                    inactiveTrackColor: tok.line,
                    thumbColor: tok.pri,
                    overlayColor: tok.pri.withValues(alpha: 0.14),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 10,
                      elevation: 2,
                      pressedElevation: 4,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 20,
                    ),
                    tickMarkShape: SliderTickMarkShape.noTickMark,
                    valueIndicatorColor: tok.pri,
                    valueIndicatorTextStyle: TextStyle(
                      color: onPri,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: Slider(
                    key: const ValueKey('content_scale_slider'),
                    min: _min.toDouble(),
                    max: _max.toDouble(),
                    divisions: _max - _min,
                    value: clamped.toDouble(),
                    label: '$clamped%',
                    onChanged: (v) => onChanged(v.round()),
                    onChangeEnd: (v) => onChangeEnd(v.round()),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          '$_min%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tok.muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          '$_max%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tok.muted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const ValueKey('content_scale_step_down'),
                onPressed: clamped <= _min ? null : () => onStep(-10),
                style: stepStyle,
                child: const Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text('−10%'),
                ),
              ),
              OutlinedButton(
                key: const ValueKey('content_scale_reset'),
                onPressed: clamped == 100 ? null : onReset,
                style: stepStyle,
                child: const Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text('100%'),
                ),
              ),
              OutlinedButton(
                key: const ValueKey('content_scale_step_up'),
                onPressed: clamped >= _max ? null : () => onStep(10),
                style: stepStyle,
                child: const Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text('+10%'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(LucideIcons.info, size: 14, color: tok.muted),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  keepsRing
                      ? 'يكبّر النصوص والعدّاد والمسافات داخل الحلقة؛ '
                            'الحلقة نفسها لا تتغيّر، ولا يتأثّر بحجم خط الهاتف.'
                      : 'يكبّر النصوص والعدّاد والمسافات داخل الأداة، '
                            'ولا يتأثّر بحجم خط هاتفك '
                            'ولا يغيّر حجمها على الشاشة.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: tok.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The dark wallpaper every preview sits on, exactly as the design will look
/// on the home screen. There is no light/dark preview toggle.
class _WallpaperStage extends StatelessWidget {
  const _WallpaperStage({required this.child, this.height, this.padding});
  final Widget child;
  final double? height;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const RadialGradient(
          center: Alignment(0, -1.1),
          radius: 1.4,
          colors: [Color(0xFF4C5751), Color(0xFF141A17)],
        ),
      ),
      child: Center(child: child),
    );
  }
}

/// A preview fitted inside the available width and [maxHeight], keeping the
/// design's own aspect ratio.
class _FittedPreview extends StatelessWidget {
  const _FittedPreview({
    required this.controller,
    required this.config,
    required this.maxHeight,
    this.hijriLabel,
  });

  final PrayerController controller;
  final PrayerWidgetConfig config;
  final double maxHeight;
  final String? hijriLabel;

  @override
  Widget build(BuildContext context) {
    final shape = PrayerWidgetPreview.sizeFor(config.family);
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = math.min(
          constraints.maxWidth / shape.width,
          maxHeight / shape.height,
        );
        return SizedBox(
          width: shape.width * scale,
          height: shape.height * scale,
          child: PrayerWidgetPreview(
            controller: controller,
            config: config,
            hijriLabel: hijriLabel,
          ),
        );
      },
    );
  }
}

class _DesignCard extends StatelessWidget {
  const _DesignCard({
    required this.controller,
    required this.family,
    required this.selected,
    required this.onTap,
    this.hijriLabel,
  });

  final PrayerController controller;
  final PrayerWidgetFamily family;
  final String? hijriLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final onPri = tok.pri.computeLuminance() > 0.5
        ? KhatwaTokens.dark.bg
        : KhatwaTokens.light.card;
    return InkWell(
      key: ValueKey('widget_family_${family.key}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: tok.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? tok.pri : tok.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _WallpaperStage(
                  height: 128,
                  padding: const EdgeInsets.all(5),
                  child: _FittedPreview(
                    hijriLabel: hijriLabel,
                    controller: controller,
                    config: PrayerWidgetConfig.defaultsFor(family),
                    maxHeight: 118,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  family.arabic,
                  maxLines: 2,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                  ),
                ),
                Text(
                  family.sizeLabel,
                  maxLines: 1,
                  style: TextStyle(fontSize: 12, color: tok.muted),
                ),
              ],
            ),
            if (selected)
              PositionedDirectional(
                top: 0,
                end: 0,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: tok.pri,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(LucideIcons.check, size: 14, color: onPri),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlacedWidgetRow extends StatelessWidget {
  const _PlacedWidgetRow({
    required this.instance,
    required this.family,
    required this.onTap,
  });

  final Map<String, Object?> instance;
  final PrayerWidgetFamily family;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final id = (instance['id'] as num?)?.toInt();
    return InkWell(
      key: ValueKey('widget_instance_$id'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: tok.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tok.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                family.arabic,
                maxLines: 2,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'تخصيص',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: tok.pri,
              ),
            ),
            Icon(LucideIcons.chevronLeft, size: 18, color: tok.muted),
          ],
        ),
      ),
    );
  }
}

class _ElementColorRow extends StatelessWidget {
  const _ElementColorRow({
    required this.element,
    required this.value,
    required this.expanded,
    required this.onToggle,
    required this.onPick,
    required this.onWheel,
  });

  final _Element element;
  final int value;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<int> onPick;
  final VoidCallback onWheel;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: ValueKey('element_row_${element.keyPrefix}'),
          onTap: onToggle,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: tok.bg.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Color(value),
                    shape: BoxShape.circle,
                    border: Border.all(color: tok.line, width: 2),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    element.label,
                    maxLines: 2,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    prayerWidgetSwatchName(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: tok.muted),
                  ),
                ),
                Icon(
                  expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 18,
                  color: tok.muted,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 9,
                  runSpacing: 9,
                  children: [
                    for (var i = 0; i < kPrayerWidgetPalette.length; i++)
                      _ColorDot(
                        key: ValueKey('${element.keyPrefix}_color_$i'),
                        color: Color(kPrayerWidgetPalette[i].argb),
                        selected: value == kPrayerWidgetPalette[i].argb,
                        onTap: () => onPick(kPrayerWidgetPalette[i].argb),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                _ColorWheelButton(
                  key: ValueKey('${element.keyPrefix}_color_wheel'),
                  color: Color(value),
                  onTap: onWheel,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.label,
    required this.sub,
    required this.trailing,
  });

  final String label;
  final String sub;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: tok.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tok.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
                Text(
                  sub,
                  style: TextStyle(fontSize: 12, height: 1.4, color: tok.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.selected,
    required this.onTap,
    super.key,
  });
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final ink = color.computeLuminance() > 0.55
        ? const Color(0xFF14181A)
        : Colors.white;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? tok.pri : tok.line,
            width: selected ? 3 : 1,
          ),
        ),
        child: selected ? Icon(LucideIcons.check, size: 17, color: ink) : null,
      ),
    );
  }
}

String _hexColor(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// A background choice button with a small visual sample of the surface.
class _BackgroundChoice extends StatelessWidget {
  const _BackgroundChoice({
    required this.background,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final PrayerWidgetBackground background;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? tok.soft : tok.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? tok.pri : tok.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: tok.line),
              ),
              child: background == PrayerWidgetBackground.transparent
                  ? Icon(LucideIcons.ban, size: 13, color: tok.muted)
                  : CustomPaint(
                      painter: PrayerWidgetSurfacePainter(
                        background: background,
                        radius: 12,
                      ),
                    ),
            ),
            const SizedBox(width: 7),
            Text(
              background.arabic,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the full colour wheel dialog. [onPreview] fires while the member
/// drags so the customisation preview updates live; the dialog returns the
/// chosen ARGB on «تم» and null when cancelled (the caller restores).
class _PrayerColorPickerDialog extends StatefulWidget {
  const _PrayerColorPickerDialog({
    required this.initial,
    required this.onPreview,
  });

  final int initial;
  final ValueChanged<int> onPreview;

  @override
  State<_PrayerColorPickerDialog> createState() =>
      _PrayerColorPickerDialogState();
}

class _PrayerColorPickerDialogState extends State<_PrayerColorPickerDialog> {
  late HSVColor _hsv;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(Color(widget.initial));
  }

  int get _argb => _hsv.toColor().toARGB32();

  void _set(HSVColor next) {
    setState(() => _hsv = next);
    widget.onPreview(_argb);
  }

  void _onWheel(Offset local, Size size) {
    final centre = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 6;
    final d = local - centre;
    final saturation = radius <= 0
        ? 0.0
        : (d.distance / radius).clamp(0.0, 1.0);
    var hue = math.atan2(d.dy, d.dx) * 180 / math.pi;
    if (hue < 0) hue += 360;
    _set(HSVColor.fromAHSV(1, hue, saturation, _hsv.value));
  }

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final color = _hsv.toColor();
    return KhatwaDialogCard(
      icon: LucideIcons.palette,
      title: 'اختر لوناً',
      subtitle: _hexColor(_argb),
      child: KhatwaDialogBody(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = Size(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      return GestureDetector(
                        key: const ValueKey('color_wheel_picker'),
                        behavior: HitTestBehavior.opaque,
                        onPanDown: (d) => _onWheel(d.localPosition, size),
                        onPanUpdate: (d) => _onWheel(d.localPosition, size),
                        child: CustomPaint(
                          painter: _HueWheelPainter(hsv: _hsv),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: tok.line, width: 2),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'الإضاءة',
                    style: TextStyle(fontSize: 13, color: tok.muted),
                  ),
                ),
                Text(
                  _hexColor(_argb),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            Slider(
              key: const ValueKey('color_picker_value'),
              value: _hsv.value,
              onChanged: (v) => _set(_hsv.withValue(v)),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop<int>(),
                    child: const Text('إلغاء'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('color_picker_done'),
                    onPressed: () => Navigator.of(context).pop<int>(_argb),
                    child: const Text('تم'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HueWheelPainter extends CustomPainter {
  const _HueWheelPainter({required this.hsv});
  final HSVColor hsv;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 6;
    final rect = Rect.fromCircle(center: centre, radius: radius);
    final hue = Paint()
      ..shader = const SweepGradient(
        colors: [
          Color(0xFFFF0000),
          Color(0xFFFFFF00),
          Color(0xFF00FF00),
          Color(0xFF00FFFF),
          Color(0xFF0000FF),
          Color(0xFFFF00FF),
          Color(0xFFFF0000),
        ],
      ).createShader(rect);
    canvas.drawCircle(centre, radius, hue);
    final white = Paint()
      ..shader = RadialGradient(
        colors: [Colors.white, Colors.white.withValues(alpha: 0)],
      ).createShader(rect);
    canvas.drawCircle(centre, radius, white);
    if (hsv.value < 1) {
      canvas.drawCircle(
        centre,
        radius,
        Paint()..color = Colors.black.withValues(alpha: 1 - hsv.value),
      );
    }
    final angle = hsv.hue * math.pi / 180;
    final point = Offset(
      centre.dx + math.cos(angle) * hsv.saturation * radius,
      centre.dy + math.sin(angle) * hsv.saturation * radius,
    );
    canvas
      ..drawCircle(
        point,
        10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.white,
      )
      ..drawCircle(
        point,
        11.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.black54,
      );
  }

  @override
  bool shouldRepaint(covariant _HueWheelPainter old) => old.hsv != hsv;
}

/// The wheel entry point beside the preset swatches.
class _ColorWheelButton extends StatelessWidget {
  const _ColorWheelButton({
    required this.color,
    required this.onTap,
    super.key,
  });

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final argb = color.toARGB32();
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: tok.bg.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tok.line),
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            const SizedBox(
              width: 26,
              height: 26,
              child: CustomPaint(painter: _WheelIconPainter()),
            ),
            Text(
              'عجلة الألوان',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: tok.ink,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: tok.line),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _hexColor(argb),
                  style: TextStyle(
                    fontSize: 12,
                    color: tok.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WheelIconPainter extends CustomPainter {
  const _WheelIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1;
    final rect = Rect.fromCircle(center: centre, radius: radius);
    canvas
      ..drawCircle(
        centre,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..shader = const SweepGradient(
            colors: [
              Color(0xFFFF0000),
              Color(0xFFFFFF00),
              Color(0xFF00FF00),
              Color(0xFF00FFFF),
              Color(0xFF0000FF),
              Color(0xFFFF00FF),
              Color(0xFFFF0000),
            ],
          ).createShader(rect),
      )
      ..drawCircle(centre, radius - 5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _WheelIconPainter oldDelegate) => false;
}
