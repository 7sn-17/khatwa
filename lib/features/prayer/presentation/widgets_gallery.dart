import 'dart:async';
import 'dart:convert';

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/widget_snapshot.dart';
import 'package:khatwa/features/prayer/presentation/widget_preview.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The widgets gallery: pick a family and size, tune every element's colour
/// with a live preview that mirrors the native widget, edit a specific placed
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
  bool _previewDark = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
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
    if (!mounted) return;
    setState(() {
      _config = saved ?? const PrayerWidgetConfig();
      _loaded = true;
    });
    unawaited(_refreshInstances());
  }

  Future<void> _refreshInstances() async {
    List<Map<String, Object?>> instances;
    try {
      instances = await PrayerDevice.widgetInstances();
    } on Object {
      return;
    }
    if (!mounted) return;
    setState(() {
      _instances = instances;
      if (instances.isNotEmpty && _editingWidgetId == null) {
        final first = instances.first;
        final parsed = _parseConfig(first['config']);
        _editingWidgetId = (first['id'] as num?)?.toInt();
        _config = (parsed ?? _config).copyWith(
          family:
              _familyFromKey(first['family']) ??
              parsed?.family ??
              _config.family,
          size: _sizeFromKey(first['size']) ?? parsed?.size ?? _config.size,
        );
      }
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
      setState(() => _editingWidgetId = null);
    }
    var next = _config.copyWith(family: family);
    // The image family is a photo first: a fresh default starts translucent
    // enough that the time-of-day image is actually visible.
    if (family == PrayerWidgetFamily.gridImage &&
        _config.opacity >= 0.9 &&
        _config.backgroundColor == 0xFF13211D) {
      next = next.copyWith(opacity: 0.55);
    }
    await _change(next);
  }

  Future<void> _chooseSize(PrayerWidgetSize size) async {
    if (_editingWidgetId != null && size != _config.size) {
      setState(() => _editingWidgetId = null);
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
          final isCircle = _config.family == PrayerWidgetFamily.circular;
          final onPri = tok.pri.computeLuminance() > 0.5
              ? KhatwaTokens.dark.bg
              : KhatwaTokens.light.card;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 34),
            children: [
              Text(
                'اختر الشكل والحجم، وخصّص لون كل عنصر على حدة، وشاهد '
                'المعاينة الحية مطابقةً لما سيظهر على شاشتك الرئيسية. '
                'كل أداة مثبتة تحفظ ألوانها وحدها.',
                style: TextStyle(fontSize: 13, height: 1.5, color: tok.muted),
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
              _PreviewStage(
                controller: c,
                config: _config,
                dark: _previewDark,
                onToggle: (dark) => setState(() => _previewDark = dark),
              ),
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
              const SizedBox(height: 6),
              Text(
                _config.family.hint,
                style: TextStyle(fontSize: 12, height: 1.45, color: tok.muted),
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
              const SizedBox(height: 20),
              const _SectionLabel('الألوان — لكل عنصر لونه'),
              const SizedBox(height: 4),
              Text(
                isCircle
                    ? 'الدائرة شفافة بالكامل؛ اختر لون الحلقة، والعدّاد، '
                          'واسم الصلاة، ووقتها. الأبيض والأسود والألوان '
                          'المنتقاة متاحة لكل عنصر على حدة.'
                    : 'اختر لون التمييز، والعنوان، واسم الصلاة، ووقت الصلاة، '
                          'والعدّاد، والخلفية. يمكنك جعل المعاينة داكنة أو '
                          'فاتحة لتتأكد من الوضوح على خلفيتك.',
                style: TextStyle(fontSize: 12, height: 1.45, color: tok.muted),
              ),
              const SizedBox(height: 12),
              _ColorField(
                keyPrefix: 'ring',
                label: isCircle ? 'حلقة التقدم' : 'التمييز / الصلاة القادمة',
                value: _config.ringColor,
                onPick: (v) =>
                    unawaited(_change(_config.copyWith(ringColor: v))),
              ),
              const SizedBox(height: 14),
              _ColorField(
                keyPrefix: 'countdown',
                label: 'العدّاد التنازلي',
                value: _config.countdownColor,
                onPick: (v) =>
                    unawaited(_change(_config.copyWith(countdownColor: v))),
              ),
              const SizedBox(height: 14),
              _ColorField(
                keyPrefix: 'name',
                label: 'اسم الصلاة',
                value: _config.nameColor,
                onPick: (v) =>
                    unawaited(_change(_config.copyWith(nameColor: v))),
              ),
              const SizedBox(height: 14),
              _ColorField(
                keyPrefix: 'time',
                label: 'وقت الصلاة',
                value: _config.timeColor,
                onPick: (v) =>
                    unawaited(_change(_config.copyWith(timeColor: v))),
              ),
              if (!isCircle) ...[
                const SizedBox(height: 14),
                _ColorField(
                  keyPrefix: 'title',
                  label: 'العنوان والموقع',
                  value: _config.titleColor,
                  onPick: (v) =>
                      unawaited(_change(_config.copyWith(titleColor: v))),
                ),
                const SizedBox(height: 14),
                _ColorField(
                  keyPrefix: 'background',
                  label: _config.family == PrayerWidgetFamily.gridImage
                      ? 'لون التغطية فوق الصورة'
                      : 'لون الخلفية',
                  value: _config.backgroundColor,
                  onPick: (v) =>
                      unawaited(_change(_config.copyWith(backgroundColor: v))),
                ),
                const SizedBox(height: 12),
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
                  min: 0,
                  max: 1,
                  divisions: 20,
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
                  'الدائرة شفافة بالكامل: لا خلفية ولا بطاقة — الحلقة '
                  'والنصوص فقط فوق خلفية الشاشة الرئيسية.',
                  style: TextStyle(fontSize: 12, color: tok.muted),
                ),
              ],
              const SizedBox(height: 16),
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
                'المعاينة مطابقة للتصميم الذي يرسمه النظام على الشاشة '
                'الرئيسية. عند اختيار أداة مثبتة يُحفظ التغيير لها وحدها؛ '
                'وعند تثبيت أداة جديدة تُحفظ الألوان معها.',
                style: TextStyle(fontSize: 12, height: 1.45, color: tok.muted),
              ),
            ],
          );
        },
      ),
    );
  }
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

class _PreviewStage extends StatelessWidget {
  const _PreviewStage({
    required this.controller,
    required this.config,
    required this.dark,
    required this.onToggle,
  });

  final PrayerController controller;
  final PrayerWidgetConfig config;
  final bool dark;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final stage = dark
        ? const [Color(0xFF12242A), Color(0xFF314C4A), Color(0xFF10201C)]
        : const [Color(0xFFF4EFE5), Color(0xFFD9E8EC), Color(0xFFEADFD1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const _SectionLabel('معاينة حية'),
            const Spacer(),
            _WallpaperToggle(
              label: 'داكنة',
              selected: dark,
              key: const ValueKey('preview_wallpaper_dark'),
              onTap: () => onToggle(true),
            ),
            const SizedBox(width: 6),
            _WallpaperToggle(
              label: 'فاتحة',
              selected: !dark,
              key: const ValueKey('preview_wallpaper_light'),
              onTap: () => onToggle(false),
            ),
          ],
        ),
        const SizedBox(height: 8),
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          constraints: const BoxConstraints(minHeight: 236),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: stage,
            ),
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned(
                left: -40,
                top: -35,
                child: _Glow(
                  size: 150,
                  color: dark
                      ? const Color(0x22FFFFFF)
                      : const Color(0x33FFFFFF),
                ),
              ),
              Positioned(
                right: -20,
                bottom: -55,
                child: _Glow(
                  size: 180,
                  color: dark
                      ? const Color(0x1A9CC8C0)
                      : const Color(0x22C7A56B),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 236),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 24,
                    horizontal: 18,
                  ),
                  child: Center(
                    child: PrayerWidgetPreview(
                      controller: controller,
                      config: config,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'خلفية المعاينة للتجربة فقط؛ الأداة نفسها شفافة أو بلون خلفيتها '
          'المختار.',
          style: TextStyle(fontSize: 11, color: tok.muted),
        ),
      ],
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}

class _WallpaperToggle extends StatelessWidget {
  const _WallpaperToggle({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    final onPri = tok.pri.computeLuminance() > 0.5
        ? KhatwaTokens.dark.bg
        : KhatwaTokens.light.card;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? tok.pri : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? tok.pri : tok.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: selected ? onPri : tok.muted,
          ),
        ),
      ),
    );
  }
}

class _ColorField extends StatelessWidget {
  const _ColorField({
    required this.keyPrefix,
    required this.label,
    required this.value,
    required this.onPick,
  });
  final String keyPrefix;
  final String label;
  final int value;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final tok = KhatwaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: Color(value),
                shape: BoxShape.circle,
                border: Border.all(color: tok.line),
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                prayerWidgetSwatchName(value),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: tok.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < kPrayerWidgetPalette.length; i++)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: _ColorDot(
                    key: ValueKey('${keyPrefix}_color_$i'),
                    color: Color(kPrayerWidgetPalette[i].argb),
                    selected: value == kPrayerWidgetPalette[i].argb,
                    onTap: () => onPick(kPrayerWidgetPalette[i].argb),
                  ),
                ),
            ],
          ),
        ),
      ],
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
    final ink = color.computeLuminance() > 0.55
        ? const Color(0xFF10201C)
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
            color: selected ? tok.ink : tok.line,
            width: selected ? 3 : 1,
          ),
        ),
        child: selected ? Icon(LucideIcons.check, size: 17, color: ink) : null,
      ),
    );
  }
}
