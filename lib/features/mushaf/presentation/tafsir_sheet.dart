import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/application/tafsir_providers.dart';
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_text_index.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/data/tafsir_source.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_glass_sheet.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/tafsir_highlight.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the approved tafsir sheet (v4) for a selection or a page's ayahs.
///
/// [locations] are the `surah:ayah` locations, in reading order, and [page] is
/// a printed page that shows them. The sheet is content-sized and slides over
/// the still-visible, dimmed mushaf.
Future<void> showTafsirSheet(
  BuildContext context, {
  required List<String> locations,
  required int page,
  ReaderTheme? readerTheme,
}) {
  if (locations.isEmpty) return Future<void>.value();
  final theme = readerTheme ?? mushafGlassThemeOf(context);
  return showMushafGlassSheet<void>(
    context: context,
    theme: theme,
    maxHeightFactor: 0.84,
    builder: (context) => TafsirSheet(
      locations: locations,
      page: page,
      readerTheme: readerTheme ?? theme,
    ),
  );
}

/// The tafsir of one selected ayah.
class TafsirAyah {
  /// Creates one entry.
  const TafsirAyah({
    required this.location,
    required this.surah,
    required this.ayah,
    required this.words,
    required this.tafsir,
    this.note,
  });

  /// `surah:ayah`.
  final String location;

  /// The surah number.
  final int surah;

  /// The ayah number inside its surah.
  final int ayah;

  /// The ayah's own words, gathered across the pages it is printed on.
  final List<QcfAyahWord> words;

  /// The explanation, or null when this book has none for the ayah.
  final String? tafsir;

  /// The publisher's footnote, when it published one.
  final String? note;

  /// The ayah's plain text, whole — including when the mushaf splits it
  /// across two printed pages.
  String get text => words.map((word) => word.text).join(' ');
}

/// The copied/shared text for one tafsir entry: the ayah plus its selected
/// tafsir, with the book named as the member sees it in the picker.
String tafsirShareText({
  required AppLocalizations l10n,
  required bool arabic,
  required TafsirAyah? entry,
  required TafsirManifest? manifest,
  required String? sourceId,
}) {
  if (entry == null) return '';
  final names = mushafSurahNames(l10n);
  final name = entry.surah >= 1 && entry.surah <= names.length
      ? names[entry.surah - 1]
      : '';
  final source = manifest?.byId(sourceId ?? '');
  final book = source?.shortNameFor(arabic: arabic) ?? '';
  final buffer = StringBuffer()
    ..writeln(l10n.tafsirShareHeader(name, '${entry.ayah}'))
    ..writeln()
    ..writeln('﴿${entry.text.trim()}﴾')
    ..writeln();
  if (book.isNotEmpty) {
    buffer
      ..writeln(l10n.tafsirShareBook(book))
      ..writeln(entry.tafsir ?? l10n.tafsirMissing)
      ..writeln();
  } else {
    buffer
      ..writeln(entry.tafsir ?? l10n.tafsirMissing)
      ..writeln();
  }
  buffer.write(l10n.tafsirShareFooter);
  return buffer.toString().trim();
}

/// The ayah card's font size, scaled smoothly down as the ayah gets longer.
///
/// Short ayahs keep the approved 27.5; between 40 and 340 characters the size
/// eases (smoothstep) down to 16 so long ayahs (Al-Baqarah 212, Ayat al-Kursi,
/// 2:282) wrap into fewer, more compact lines. The system text scale still
/// applies on top, so large system fonts are respected without ever clipping.
double tafsirAyahFontSize(String text) {
  const full = 27.5;
  const compact = 16.0;
  const start = 40.0;
  const end = 340.0;
  final length = text.trim().runes.length.toDouble();
  if (length <= start) return full;
  final t = ((length - start) / (end - start)).clamp(0.0, 1.0);
  final eased = t * t * (3 - 2 * t);
  return full - (full - compact) * eased;
}

/// The tafsir sheet: ONE ayah at a time, in the approved v4 composition.
class TafsirSheet extends ConsumerStatefulWidget {
  /// Creates the sheet.
  const TafsirSheet({
    required this.locations,
    required this.page,
    this.readerTheme,
    super.key,
  });

  /// The selected `surah:ayah` locations, in reading order.
  final List<String> locations;

  /// A printed page that shows the selection, for gathering the ayah words.
  final int page;

  /// The reader-only theme in force when the sheet opened.
  final ReaderTheme? readerTheme;

  @override
  ConsumerState<TafsirSheet> createState() => _TafsirSheetState();
}

class _TafsirSheetState extends ConsumerState<TafsirSheet> {
  TafsirManifest? _manifest;
  String? _sourceId;
  List<QcfAyah>? _ayahs;
  final Map<String, TafsirAyah> _cache = <String, TafsirAyah>{};
  String? _location;
  int _index = 0;
  late int _currentPage;
  Map<int, List<String>> _pageLocations = const <int, List<String>>{};
  bool _loading = false;
  bool _failed = false;

  /// Guards against a slow read of one book/ayah landing after another was
  /// picked.
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _currentPage = widget.page;
    unawaited(_open());
  }

  Future<void> _open() async {
    final token = ++_token;
    try {
      final manifest = await ref.read(tafsirStoreProvider).manifest();
      if (!mounted || token != _token) return;
      // Show the selected ayah's tafsir immediately; the full Quran index is
      // loaded in the background so an unavailable/slow pack never blocks the
      // sheet. Until then the page's own ayahs remain navigable.
      final fallback = <QcfAyah>[
        for (final location in widget.locations)
          QcfAyah(location: location, text: '', page: widget.page),
      ];
      final initial = fallback.first;
      setState(() {
        _manifest = manifest;
        _sourceId = manifest.defaultSource?.id;
        _ayahs = fallback;
        _index = 0;
        _location = initial.location;
        _failed = false;
      });
      unawaited(_loadFullIndex(token, fallback));
      await _loadLocation(token, initial);
    } on Object {
      _fail(token);
    }
  }

  /// Replaces the page-local fallback list with the whole Quran's ayah order
  /// once the bundled pack index is ready, keeping the current ayah selected.
  Future<void> _loadFullIndex(int token, List<QcfAyah> fallback) async {
    try {
      final runtime = await ref.read(qcfRuntimeProvider.future);
      final ayahs = await runtime.index.ensure();
      final pageLocations = await runtime.index.pageLocations();
      if (!mounted || token != _token || ayahs.isEmpty) return;
      final current = _location;
      var index = current == null
          ? -1
          : ayahs.indexWhere((ayah) => ayah.location == current);
      if (index < 0) {
        for (final wanted in widget.locations) {
          index = ayahs.indexWhere((ayah) => ayah.location == wanted);
          if (index >= 0) break;
        }
      }
      if (index < 0) return;
      setState(() {
        _ayahs = ayahs;
        _pageLocations = pageLocations;
        _index = index;
        if (current == null || ayahs[index].location == current) {
          _location = ayahs[index].location;
        }
        final pageList = pageLocations[_currentPage];
        if (pageList == null || !pageList.contains(ayahs[index].location)) {
          _currentPage = ayahs[index].page;
        }
      });
      // The fallback entry had no ayah words; refresh it with real words now
      // that the pack is available.
      if (_location == ayahs[index].location && _cache.containsKey(_location)) {
        final existing = _cache[_location!]!;
        if (existing.words.isEmpty) {
          _cache.remove(_location);
          await _loadLocation(token, ayahs[index]);
        }
      }
    } on Object {
      // Keep the page-local fallback navigation.
      if (fallback.isEmpty) return;
    }
  }

  Future<TafsirAyah> _buildEntry(QcfAyah ayah, String? sourceId) async {
    final parts = ayah.location.split(':');
    final surah = int.parse(parts.first);
    final number = int.parse(parts.last);
    final store = ref.read(tafsirStoreProvider);
    final data = ref.read(qcfRuntimeProvider).value?.data;
    final words = data == null
        ? const <QcfAyahWord>[]
        : await data.ayahWords(ayah.location, nearPage: ayah.page);
    return TafsirAyah(
      location: ayah.location,
      surah: surah,
      ayah: number,
      words: words,
      tafsir: sourceId == null
          ? null
          : await store.ayah(sourceId, surah, number),
      note: sourceId == null ? null : await store.note(sourceId, surah, number),
    );
  }

  Future<void> _loadLocation(int token, QcfAyah ayah) async {
    if (!mounted || token != _token) return;
    if (_cache.containsKey(ayah.location)) {
      setState(() {
        _loading = false;
        _failed = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final entry = await _buildEntry(ayah, _sourceId);
      if (!mounted || token != _token) return;
      setState(() {
        _cache[ayah.location] = entry;
        _loading = false;
      });
    } on Object {
      _fail(token);
    }
  }

  void _fail(int token) {
    if (!mounted || token != _token) return;
    setState(() {
      _failed = true;
      _loading = false;
    });
  }

  void _pick(TafsirSource source) {
    if (_sourceId == source.id) return;
    setState(() {
      _sourceId = source.id;
      _cache.clear();
    });
    final ayah = _currentAyah;
    if (ayah == null) return;
    unawaited(_loadLocation(++_token, ayah));
  }

  QcfAyah? get _currentAyah {
    final ayahs = _ayahs;
    if (ayahs == null || ayahs.isEmpty) return null;
    return ayahs[_index.clamp(0, ayahs.length - 1)];
  }

  TafsirAyah? get _current {
    final location = _location;
    if (location == null) return null;
    return _cache[location];
  }

  void _selectAyah(QcfAyah ayah) {
    final ayahs = _ayahs;
    if (ayahs == null) return;
    final index = ayahs.indexWhere((item) => item.location == ayah.location);
    if (index < 0) return;
    final pageList = _pageLocations[_currentPage];
    final onCurrentPage = pageList == null
        ? ayah.page == _currentPage
        : pageList.contains(ayah.location);
    setState(() {
      _index = index;
      _location = ayah.location;
      if (!onCurrentPage) _currentPage = ayah.page;
    });
    final token = ++_token;
    if (!_cache.containsKey(ayah.location)) {
      unawaited(_loadLocation(token, ayah));
    }
  }

  /// All ayah numbers printed on the page the current ayah belongs to.
  List<QcfAyah> get _pageAyahs {
    final ayahs = _ayahs;
    final current = _currentAyah;
    if (ayahs == null || current == null) return const <QcfAyah>[];
    final locations = _pageLocations[_currentPage];
    if (locations != null && locations.isNotEmpty) {
      final byLocation = <String, QcfAyah>{
        for (final ayah in ayahs) ayah.location: ayah,
      };
      final pageAyahs = <QcfAyah>[];
      for (final location in locations) {
        final ayah = byLocation[location];
        if (ayah != null) pageAyahs.add(ayah);
      }
      if (pageAyahs.any((ayah) => ayah.location == current.location)) {
        return pageAyahs;
      }
    }
    final pageAyahs = ayahs.where((ayah) => ayah.page == _currentPage).toList();
    if (pageAyahs.isEmpty) return <QcfAyah>[current];
    if (!pageAyahs.any((ayah) => ayah.location == current.location)) {
      pageAyahs.add(current);
    }
    return pageAyahs;
  }

  void _selectRelative(int delta) {
    final ayahs = _ayahs;
    if (ayahs == null || ayahs.isEmpty) return;
    final next = (_index + delta).clamp(0, ayahs.length - 1);
    if (next == _index) return;
    final ayah = ayahs[next];
    final pageList = _pageLocations[_currentPage];
    final onCurrentPage = pageList == null
        ? ayah.page == _currentPage
        : pageList.contains(ayah.location);
    setState(() {
      _index = next;
      _location = ayah.location;
      if (!onCurrentPage) _currentPage = ayah.page;
    });
    final token = ++_token;
    if (!_cache.containsKey(ayah.location)) {
      unawaited(_loadLocation(token, ayah));
    }
  }

  /// The whole copied/shared message: the shown ayah, the tafsir the member
  /// selected (named as الميسّر / المختصر), and the source it came from.
  String _asText(AppLocalizations l10n, bool arabic) => tafsirShareText(
    l10n: l10n,
    arabic: arabic,
    entry: _current,
    manifest: _manifest,
    sourceId: _sourceId,
  );

  Future<void> _copy(bool arabic) async {
    if (_current == null) return;
    final l10n = AppLocalizations.of(context);
    await Clipboard.setData(ClipboardData(text: _asText(l10n, arabic)));
    if (!mounted) return;
    KhatwaToast.show(context, title: l10n.tafsirCopied);
  }

  Future<void> _share(bool arabic) async {
    if (_current == null) return;
    final l10n = AppLocalizations.of(context);
    try {
      await SharePlus.instance.share(ShareParams(text: _asText(l10n, arabic)));
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.readerShareFailed,
        type: ToastType.error,
      );
    }
  }

  String _surahLabel(AppLocalizations l10n) {
    final entry = _current;
    final first =
        entry?.surah ?? int.tryParse(widget.locations.first.split(':').first);
    final names = mushafSurahNames(l10n);
    final name = first != null && first >= 1 && first <= names.length
        ? names[first - 1]
        : '';
    return l10n.mushafSurahName(name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final dark =
        widget.readerTheme?.isDark ??
        Theme.of(context).brightness == Brightness.dark;
    final colors = _TafsirColors(dark: dark);
    final manifest = _manifest;
    final ayahs = _ayahs;
    final hasPrevious = _index > 0;
    final hasNext = ayahs != null && _index < ayahs.length - 1;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Stack(
          children: <Widget>[
            Positioned(
              top: -90,
              right: -70,
              child: IgnorePointer(
                child: Container(
                  width: 230,
                  height: 230,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: <Color>[
                        colors.emerald.withValues(alpha: dark ? 0.24 : 0.08),
                        colors.emerald.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: -70,
              left: -80,
              child: IgnorePointer(
                child: Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: <Color>[
                        colors.gold.withValues(alpha: dark ? 0.14 : 0.07),
                        colors.gold.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: colors.border.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _Header(
                    title: l10n.tafsirTitle,
                    subtitle: _surahLabel(l10n),
                    manifest: manifest,
                    sourceId: _sourceId,
                    arabic: arabic,
                    colors: colors,
                    onPick: _pick,
                    onCopy: () => unawaited(_copy(arabic)),
                    onShare: () => unawaited(_share(arabic)),
                    copyTooltip: l10n.copy,
                    shareTooltip: l10n.share,
                  ),
                  const SizedBox(height: 18),
                  Flexible(child: _body(l10n, colors)),
                  if (ayahs != null && ayahs.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 12),
                    _AyahNav(
                      pageAyahs: _pageAyahs,
                      currentLocation: _location,
                      colors: colors,
                      previousTooltip: l10n.readerPrevAyah,
                      nextTooltip: l10n.readerNextAyah,
                      hasPrevious: hasPrevious,
                      hasNext: hasNext,
                      onPrevious: () => _selectRelative(-1),
                      onNext: () => _selectRelative(1),
                      onSelectAyah: _selectAyah,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(AppLocalizations l10n, _TafsirColors colors) {
    final entry = _current;
    if (_failed && entry == null) {
      return _Note(
        text: l10n.tafsirLoadFailed,
        colors: colors,
        retryLabel: l10n.retry,
        onRetry: () => unawaited(_open()),
      );
    }
    if (entry == null) {
      if (!_loading && _location == null) {
        return _Note(text: l10n.tafsirMissing, colors: colors);
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(child: KhatwaSpinner(color: colors.sub)),
      );
    }
    final tafsir = entry.tafsir;
    final content = SingleChildScrollView(
      key: ValueKey<String>(entry.location),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _AyahCard(entry: entry, colors: colors),
          const SizedBox(height: 24),
          if (tafsir == null)
            Text(
              l10n.tafsirMissing,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.justify,
              style: _plex(15.5, FontWeight.w400, colors.sub, h: 1.95),
            )
          else
            RichText(
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.justify,
              text: TextSpan(
                style: _plex(17.5, FontWeight.w400, colors.ink, h: 1.95),
                children: <InlineSpan>[
                  for (final span in highlightTafsir(tafsir))
                    TextSpan(
                      text: span.text,
                      style: switch (span.kind) {
                        TafsirHighlightKind.emerald => TextStyle(
                          fontWeight: FontWeight.w700,
                          color: colors.highlightEmerald,
                        ),
                        TafsirHighlightKind.gold => TextStyle(
                          fontWeight: FontWeight.w700,
                          color: colors.highlightGold,
                        ),
                        null => null,
                      },
                    ),
                ],
              ),
            ),
          if (entry.note != null) ...<Widget>[
            const SizedBox(height: 16),
            Text(
              entry.note!,
              textDirection: TextDirection.rtl,
              style: _plex(12.5, FontWeight.w400, colors.sub, h: 1.85),
            ),
          ],
        ],
      ),
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 300),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: <Widget>[...previous, ?current],
      ),
      transitionBuilder: (child, animation) {
        if (reduceMotion) return child;
        final slide = Tween<Offset>(
          begin: const Offset(0.08, 0),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: slide,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.98, end: 1).animate(animation),
              child: child,
            ),
          ),
        );
      },
      child: content,
    );
  }
}

TextStyle _plex(double s, FontWeight w, Color c, {double h = 1.4}) => TextStyle(
  fontFamily: 'IBM Plex Sans Arabic',
  fontSize: s,
  fontWeight: w,
  color: c,
  height: h,
);

/// The approved v4 sheet palette, day and night.
class _TafsirColors {
  const _TafsirColors({required this.dark});

  final bool dark;

  Color get sheet => dark ? const Color(0xFF12211C) : const Color(0xFFFDFEFD);
  Color get ink => dark ? const Color(0xFFF2F7F4) : const Color(0xFF17302A);
  Color get sub => dark ? const Color(0xFF93AFA3) : const Color(0xFF648076);
  Color get border => dark ? const Color(0xFF223E35) : const Color(0xFFE1EBE4);
  Color get segBg => dark ? const Color(0xFF0C1A15) : const Color(0xFFEFF4F1);
  Color get emerald => const Color(0xFF0E5A4F);
  Color get mint => const Color(0xFF2FBF9B);
  Color get gold => const Color(0xFFC08A2E);
  Color get goldText => const Color(0xFF9C6D1C);
  Color get highlightEmerald => dark ? mint : emerald;
  Color get highlightGold => dark ? const Color(0xFFE3B95C) : goldText;
  Color get cardTop => dark ? const Color(0xFF123A31) : const Color(0xFFF2F7F3);
  Color get cardBottom =>
      dark ? const Color(0xFF0C2721) : const Color(0xFFEAF2EC);
  Color get cardBorder =>
      dark ? const Color(0xFF2C5245) : const Color(0xFFD8E4DA);
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.subtitle,
    required this.manifest,
    required this.sourceId,
    required this.arabic,
    required this.colors,
    required this.onPick,
    required this.onCopy,
    required this.onShare,
    required this.copyTooltip,
    required this.shareTooltip,
  });

  final String title;
  final String subtitle;
  final TafsirManifest? manifest;
  final String? sourceId;
  final bool arabic;
  final _TafsirColors colors;
  final ValueChanged<TafsirSource> onPick;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  final String copyTooltip;
  final String shareTooltip;

  @override
  Widget build(BuildContext context) {
    final sources = manifest?.sources ?? const <TafsirSource>[];
    return LayoutBuilder(
      builder: (context, constraints) {
        final controls = Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (sources.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (constraints.maxWidth - 98).clamp(120.0, 360.0),
                ),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: colors.segBg,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: colors.border),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        for (final source in sources)
                          _SourceSegment(
                            label: source.shortNameFor(arabic: arabic),
                            selected: source.id == sourceId,
                            colors: colors,
                            onTap: () => onPick(source),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (sources.isNotEmpty) const SizedBox(width: 10),
            _IconButton(
              icon: LucideIcons.copy,
              tooltip: copyTooltip,
              colors: colors,
              onTap: onCopy,
            ),
            const SizedBox(width: 8),
            _IconButton(
              icon: LucideIcons.share2,
              tooltip: shareTooltip,
              colors: colors,
              onTap: onShare,
            ),
          ],
        );
        return Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 10,
          children: <Widget>[
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: _plex(22, FontWeight.w700, colors.ink, h: 1.2),
                ),
                const SizedBox(height: 2),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 190),
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _plex(13.5, FontWeight.w500, colors.sub, h: 1.2),
                  ),
                ),
              ],
            ),
            controls,
          ],
        );
      },
    );
  }
}

class _SourceSegment extends StatelessWidget {
  const _SourceSegment({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final _TafsirColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(99),
          child: Container(
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? colors.emerald : Colors.transparent,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              label,
              maxLines: 1,
              style: _plex(
                14,
                selected ? FontWeight.w700 : FontWeight.w500,
                selected ? Colors.white : colors.sub,
                h: 1.25,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.icon,
    required this.tooltip,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final _TafsirColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: colors.segBg,
          shape: CircleBorder(side: BorderSide(color: colors.border)),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 40,
              height: 40,
              child: Icon(icon, size: 18, color: colors.sub),
            ),
          ),
        ),
      ),
    );
  }
}

class _AyahCard extends StatelessWidget {
  const _AyahCard({required this.entry, required this.colors});

  final TafsirAyah entry;
  final _TafsirColors colors;

  @override
  Widget build(BuildContext context) {
    final text = entry.text.trim();
    final fontSize = tafsirAyahFontSize(text);
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(26, 32, 26, 26),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: <Color>[colors.cardTop, colors.cardBottom],
              ),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: colors.cardBorder),
            ),
            child: Text(
              text,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: kQuranicFace,
                fontSize: fontSize,
                height: 2.05,
                color: colors.ink,
              ),
            ),
          ),
        ),
        Positioned(
          top: 1,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.sheet,
                border: Border.all(color: colors.gold, width: 1.6),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: Tween<double>(begin: 0.72, end: 1).animate(
                    CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutBack,
                    ),
                  ),
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: Text(
                  '${entry.ayah}',
                  key: ValueKey<String>(entry.location),
                  style: _plex(
                    15,
                    FontWeight.w700,
                    colors.highlightGold,
                    h: 1.1,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AyahNav extends StatefulWidget {
  const _AyahNav({
    required this.pageAyahs,
    required this.currentLocation,
    required this.colors,
    required this.previousTooltip,
    required this.nextTooltip,
    required this.hasPrevious,
    required this.hasNext,
    required this.onPrevious,
    required this.onNext,
    required this.onSelectAyah,
  });

  final List<QcfAyah> pageAyahs;
  final String? currentLocation;
  final _TafsirColors colors;
  final String previousTooltip;
  final String nextTooltip;
  final bool hasPrevious;
  final bool hasNext;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<QcfAyah> onSelectAyah;

  @override
  State<_AyahNav> createState() => _AyahNavState();
}

class _AyahNavState extends State<_AyahNav> {
  late List<GlobalKey> _keys;

  @override
  void initState() {
    super.initState();
    _keys = List<GlobalKey>.generate(
      widget.pageAyahs.length,
      (_) => GlobalKey(),
    );
  }

  @override
  void didUpdateWidget(covariant _AyahNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageAyahs.length != widget.pageAyahs.length) {
      _keys = List<GlobalKey>.generate(
        widget.pageAyahs.length,
        (_) => GlobalKey(),
      );
    }
    if (oldWidget.currentLocation != widget.currentLocation ||
        oldWidget.pageAyahs.length != widget.pageAyahs.length) {
      _scheduleReveal();
    }
  }

  void _scheduleReveal() {
    final index = widget.pageAyahs.indexWhere(
      (ayah) => ayah.location == widget.currentLocation,
    );
    if (index < 0 || index >= _keys.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _keys[index].currentContext;
      if (context == null || !mounted) return;
      final reduce = MediaQuery.disableAnimationsOf(context);
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.pageAyahs;
    final selectedIndex = entries.indexWhere(
      (ayah) => ayah.location == widget.currentLocation,
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          _ArrowButton(
            key: const ValueKey('tafsir_previous'),
            icon: LucideIcons.chevronRight,
            tooltip: widget.previousTooltip,
            colors: widget.colors,
            onTap: widget.hasPrevious ? widget.onPrevious : null,
          ),
          const SizedBox(width: 14),
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (var i = 0; i < entries.length; i++) ...<Widget>[
                    SizedBox(
                      key: ValueKey<String>(
                        'tafsir_page_ayah_${entries[i].location}',
                      ),
                      width: 38,
                      height: 38,
                      child: _AyahDot(
                        key: _keys[i],
                        label: '${entries[i].ayah}',
                        selected: i == selectedIndex,
                        colors: widget.colors,
                        onTap: () => widget.onSelectAyah(entries[i]),
                      ),
                    ),
                    if (i < entries.length - 1) const SizedBox(width: 10),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
          _ArrowButton(
            key: const ValueKey('tafsir_next'),
            icon: LucideIcons.chevronLeft,
            tooltip: widget.nextTooltip,
            colors: widget.colors,
            onTap: widget.hasNext ? widget.onNext : null,
          ),
        ],
      ),
    );
  }
}

class _AyahDot extends StatelessWidget {
  const _AyahDot({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final _TafsirColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? colors.gold : Colors.transparent,
            border: Border.all(
              color: selected ? colors.gold : colors.border,
              width: 1.2,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: _plex(
              13.5,
              FontWeight.w700,
              selected ? Colors.white : colors.sub,
              h: 1.1,
            ),
          ),
        ),
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({
    required this.icon,
    required this.tooltip,
    required this.colors,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final _TafsirColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: InkResponse(
          onTap: onTap,
          radius: 20,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(
              icon,
              size: 19,
              color: colors.sub.withValues(alpha: enabled ? 1 : 0.28),
            ),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    required this.text,
    required this.colors,
    this.retryLabel,
    this.onRetry,
  });

  final String text;
  final _TafsirColors colors;
  final String? retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: <Widget>[
          Text(
            text,
            textAlign: TextAlign.center,
            style: _plex(15, FontWeight.w400, colors.sub, h: 1.7),
          ),
          if (retryLabel != null && onRetry != null) ...<Widget>[
            const SizedBox(height: 12),
            TextButton(onPressed: onRetry, child: Text(retryLabel!)),
          ],
        ],
      ),
    );
  }
}
