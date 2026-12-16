import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/presentation/ayah_selection.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/share_ayah_card.dart';
import 'package:khatwa/features/mushaf/presentation/tafsir_sheet.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// The cream of the printed page and the ink on it (light / dark).
const Color _paper = Color(0xFFFBF7EE);
const Color _paperDark = Color(0xFF0B1513);
const Color _ink = Color(0xFF14110B);
const Color _inkDark = Color(0xFFF3EEE2);

/// A request to open a page with one ayah already selected.
///
/// It is the **object** that carries the request, not the string: the reader
/// makes a new one every time it means to seed again (a search hit, then an
/// ayah bookmark), so the same location asked for twice still reads as a new
/// request rather than being ignored as "unchanged".
class QcfSeed {
  /// Asks for [location] to be selected.
  const QcfSeed(this.location);

  /// The `surah:ayah` location.
  final String location;
}

/// One printed page, drawn from the QCF glyph stream in its own page font.
///
/// While the font is not yet on the phone the page is **never blank**: it
/// shows a spinner and «جاري تحميل الصفحة», and — when the fetch is slow or
/// has failed — a small weak-signal icon, so the page reads as "downloading",
/// not "broken".
///
/// The page owns its own gestures, because it owns the only thing that can
/// interpret them (the words drawn on it):
///
/// * **single tap** — clears an open selection, otherwise [onSingleTap] (the
///   reader's chrome toggle). A single tap never selects.
/// * **double tap** — while zoomed it is the reader's own fit toggle; at fit
///   scale it selects the ayah under the finger.
/// * **a drag that starts on a handle** moves that handle; every other drag is
///   left to the zoomable viewer and the pager above.
class QcfPageView extends ConsumerStatefulWidget {
  /// Creates a page view for [page] (1..604).
  const QcfPageView({
    required this.page,
    required this.wirdPages,
    required this.transform,
    required this.onSingleTap,
    required this.onToggleZoom,
    this.seed,
    this.captureKey,
    super.key,
  });

  /// The 1-based page.
  final int page;

  /// The wird's pages, fetched before the sweep reaches them.
  final List<int> wirdPages;

  /// The viewer's own matrix, so a double tap can tell fit from zoomed.
  final TransformationController transform;

  /// A tap that no selection consumed.
  final VoidCallback onSingleTap;

  /// The reader's fit ↔ zoomed toggle (a double tap while zoomed).
  final VoidCallback onToggleZoom;

  /// An ayah to select as soon as this page is ready, e.g. a search hit.
  ///
  /// Only the page that actually prints it acts on it, so a caller can hand the
  /// same location to every page.
  final QcfSeed? seed;

  /// The boundary the reader captures when it shares this page.
  ///
  /// Only the page on screen is given one, so "share this page" always means
  /// the page the member is looking at.
  final GlobalKey? captureKey;

  @override
  ConsumerState<QcfPageView> createState() => _QcfPageViewState();
}

class _QcfPageViewState extends ConsumerState<QcfPageView> {
  Future<_PageReady>? _future;
  Timer? _slowTimer;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void didUpdateWidget(covariant QcfPageView old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page) _begin();
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  void _begin() {
    _slowTimer?.cancel();
    _slow = false;
    final runtime = ref.read(qcfRuntimeProvider).value;
    if (runtime == null) {
      _future = null;
      return;
    }
    final page = widget.page;
    runtime.downloader
      ..request(page)
      ..hint(<int>[
        page - 1,
        page + 1,
      ], priority: QcfDownloader.priorityNeighbour);
    if (widget.wirdPages.isNotEmpty) {
      runtime.downloader.hint(
        widget.wirdPages,
        priority: QcfDownloader.priorityWird,
      );
    }
    _slowTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _slow = true);
    });
    _future = _load(runtime, page);
  }

  Future<_PageReady> _load(QcfRuntime runtime, int page) async {
    final data = await runtime.data.page(page);
    final loaded = await runtime.fonts.ensure(page);
    return _PageReady(data, loaded);
  }

  @override
  Widget build(BuildContext context) {
    final runtime = ref.watch(qcfRuntimeProvider).value;
    final bookmarked = ref.watch(mushafAyahBookmarksProvider).toSet();
    if (runtime == null) return const _QcfPageLoading(slow: false);
    if (_future == null) _begin();
    return FutureBuilder<_PageReady>(
      future: _future,
      builder: (context, snapshot) {
        final ready = snapshot.data;
        if (ready == null || !ready.fontLoaded) {
          return _QcfPageLoading(slow: _slow);
        }
        return _QcfPageBody(
          page: ready.page,
          transform: widget.transform,
          onSingleTap: widget.onSingleTap,
          onToggleZoom: widget.onToggleZoom,
          seed: widget.seed,
          captureKey: widget.captureKey,
          bookmarkedAyahs: bookmarked,
          onToggleBookmark: (locations) =>
              unawaited(_toggleBookmark(locations)),
        );
      },
    );
  }

  /// Marks (or clears) every ayah of [locations], and says which it did.
  Future<void> _toggleBookmark(List<String> locations) async {
    if (locations.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final before = ref.read(mushafAyahBookmarksProvider);
    final allSaved = locations.every(before.contains);
    await ref.read(mushafAyahBookmarksProvider.notifier).toggleAll(locations);
    if (!mounted) return;
    KhatwaToast.show(
      context,
      title: allSaved ? l10n.ayahBookmarkRemoved : l10n.ayahBookmarked,
      icon: allSaved ? Lu.bookmark : Lu.bookMarked,
    );
  }
}

class _PageReady {
  const _PageReady(this.page, this.fontLoaded);
  final QcfPage page;
  final bool fontLoaded;
}

/// The loading state the member sees instead of a blank page.
class _QcfPageLoading extends StatelessWidget {
  const _QcfPageLoading({required this.slow});

  final bool slow;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? _paperDark : _paper,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            KhatwaSpinner(color: dark ? _inkDark : _ink, size: 24),
            const SizedBox(height: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (slow) ...<Widget>[
                  Icon(Icons.wifi_off, size: 18, color: dark ? _inkDark : _ink),
                  const SizedBox(width: 6),
                ],
                Text(
                  l10n.mushafPageLoading,
                  style: TextStyle(
                    fontFamily: 'IBM Plex Sans Arabic',
                    fontSize: 14,
                    color: (dark ? _inkDark : _ink).withValues(alpha: 0.8),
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

/// The page itself: 15 fixed lines (8 on the two openings), justified, and the
/// ayah selection drawn over them.
class _QcfPageBody extends StatefulWidget {
  const _QcfPageBody({
    required this.page,
    required this.transform,
    required this.onSingleTap,
    required this.onToggleZoom,
    required this.bookmarkedAyahs,
    required this.onToggleBookmark,
    this.seed,
    this.captureKey,
  });

  final QcfPage page;
  final TransformationController transform;
  final VoidCallback onSingleTap;
  final VoidCallback onToggleZoom;
  final QcfSeed? seed;
  final GlobalKey? captureKey;

  /// The ayah locations saved on this device, so their lines carry a ribbon.
  final Set<String> bookmarkedAyahs;

  /// Marks (or clears) the selected ayahs.
  final ValueChanged<List<String>> onToggleBookmark;

  @override
  State<_QcfPageBody> createState() => _QcfPageBodyState();
}

class _QcfPageBodyState extends State<_QcfPageBody> {
  /// A rough height of the floating bar, used to choose above or below before
  /// the bar has been laid out (it is a constant in practice).
  static const double _barGuess = 54;

  /// How close to a word a finger may be and still pick it.
  static const double _tapSlop = 30;

  final GlobalKey _stackKey = GlobalKey();

  /// One key per drawn word, in reading order.
  List<GlobalKey> _keys = <GlobalKey>[];

  /// The ayah each drawn word belongs to, parallel to [_keys].
  List<String> _ayahOf = <String>[];

  /// The drawn line each word sits on, parallel to [_keys].
  List<int> _lineOf = <int>[];

  /// The index of the first word of each printed line.
  List<int> _lineFirst = <int>[];

  /// The distinct ayahs drawn on the page, in reading order.
  List<String> _ayahs = <String>[];

  /// Each word's rectangle, in this page's own coordinates, after layout.
  List<Rect> _rects = <Rect>[];

  AyahSelection? _selection;
  bool _dragging = false;
  bool? _draggingStart;
  Offset? _pendingTap;
  QcfSeed? _pendingSeed;

  @override
  void initState() {
    super.initState();
    _index();
    _pendingSeed = widget.seed;
  }

  @override
  void didUpdateWidget(covariant _QcfPageBody old) {
    super.didUpdateWidget(old);
    if (!identical(old.page, widget.page)) {
      _selection = null;
      _rects = <Rect>[];
      _dragging = false;
      _draggingStart = null;
      _index();
      _pendingSeed = widget.seed;
      return;
    }
    if (widget.seed != null && !identical(widget.seed, old.seed)) {
      _pendingSeed = widget.seed;
    }
  }

  /// Flattens the page's words into the parallel lists a selection needs.
  void _index() {
    final keys = <GlobalKey>[];
    final ayahOf = <String>[];
    final lineOf = <int>[];
    final lineFirst = <int>[];
    final ayahs = <String>[];
    var line = 0;
    for (final printed in widget.page.lines) {
      lineFirst.add(keys.length);
      if (printed.isText) {
        for (final word in printed.words) {
          keys.add(GlobalKey());
          ayahOf.add(word.location);
          lineOf.add(line);
          if (!ayahs.contains(word.location)) ayahs.add(word.location);
        }
        line++;
      }
    }
    _keys = keys;
    _ayahOf = ayahOf;
    _lineOf = lineOf;
    _lineFirst = lineFirst;
    _ayahs = ayahs;
  }

  /// Measures every drawn word into this page's own coordinates.
  ///
  /// Both corners are converted as **points**, never as a size: the words sit
  /// inside a `FittedBox`, which scales its child at paint time, so a
  /// pre-transform size would be wrong.
  void _measure() {
    if (!mounted) return;
    final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stack == null) return;
    final rects = <Rect>[];
    for (final key in _keys) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) {
        rects.add(Rect.zero);
        continue;
      }
      final topLeft = box.localToGlobal(Offset.zero, ancestor: stack);
      final bottomRight = box.localToGlobal(
        box.size.bottomRight(Offset.zero),
        ancestor: stack,
      );
      rects.add(Rect.fromPoints(topLeft, bottomRight));
    }
    if (_sameRects(rects, _rects)) {
      _applySeed();
      return;
    }
    setState(() {
      _rects = rects;
      _applySeed(inBuild: true);
    });
  }

  /// Selects a location handed in from outside (a search hit) once the page has
  /// been measured. It is applied once, and only by the page that prints it.
  void _applySeed({bool inBuild = false}) {
    final seed = _pendingSeed;
    if (seed == null) return;
    _pendingSeed = null;
    if (!_ayahs.contains(seed.location)) return;
    _selection = AyahSelection.single(seed.location);
    if (!inBuild) setState(() {});
  }

  static bool _sameRects(List<Rect> a, List<Rect> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i].top - b[i].top).abs() > 0.5 ||
          (a[i].left - b[i].left).abs() > 0.5 ||
          (a[i].width - b[i].width).abs() > 0.5 ||
          (a[i].height - b[i].height).abs() > 0.5) {
        return false;
      }
    }
    return true;
  }

  /// The drawn word nearest to [point], or null when it is too far away.
  ///
  /// A handle drag passes infinity, so a finger that slides off the page keeps
  /// extending the selection ayah by ayah instead of letting go.
  int? _wordAt(Offset point, {double tolerance = _tapSlop}) {
    if (_rects.isEmpty) return null;
    var best = -1;
    var bestDistance = double.infinity;
    for (var i = 0; i < _rects.length; i++) {
      final rect = _rects[i];
      if (rect.isEmpty) continue;
      final distance = _distanceTo(rect, point);
      if (distance < bestDistance) {
        bestDistance = distance;
        best = i;
      }
    }
    if (best < 0 || bestDistance > tolerance) return null;
    return best;
  }

  static double _distanceTo(Rect rect, Offset point) {
    final dx = point.dx < rect.left
        ? rect.left - point.dx
        : (point.dx > rect.right ? point.dx - rect.right : 0);
    final dy = point.dy < rect.top
        ? rect.top - point.dy
        : (point.dy > rect.bottom ? point.dy - rect.bottom : 0);
    return math.sqrt(dx * dx + dy * dy);
  }

  void _selectAyah(Offset point) {
    final index = _wordAt(point);
    if (index == null) return;
    setState(() => _selection = AyahSelection.single(_ayahOf[index]));
  }

  /// Moves one end of the selection to the ayah under the finger.
  void _dragHandle({required bool start, required Offset global}) {
    final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final selection = _selection;
    if (stack == null || selection == null) return;
    final index = _wordAt(
      stack.globalToLocal(global),
      tolerance: double.infinity,
    );
    if (index == null) return;
    final target = _ayahs.indexOf(_ayahOf[index]);
    final firstIndex = _ayahs.indexOf(selection.first);
    final lastIndex = _ayahs.indexOf(selection.last);
    if (target < 0 || firstIndex < 0 || lastIndex < 0) return;
    final a = start ? target : firstIndex;
    final b = start ? lastIndex : target;
    final lo = a < b ? a : b;
    final hi = a < b ? b : a;
    setState(() {
      _selection = AyahSelection(<String>[
        for (var i = lo; i <= hi; i++) _ayahs[i],
      ]);
    });
  }

  void _clearSelection() {
    if (_selection == null) return;
    setState(() => _selection = null);
  }

  void _handleDoubleTap(Offset local) {
    if (widget.transform.value.getMaxScaleOnAxis() > 1.01) {
      widget.onToggleZoom();
      return;
    }
    _selectAyah(local);
  }

  void _handleTap() {
    if (_selection != null) {
      _clearSelection();
      return;
    }
    widget.onSingleTap();
  }

  /// The plain Unicode text of the selection, with its reference — never the
  /// glyph codes.
  String _copiedText(AppLocalizations l10n) {
    final selection = _selection;
    if (selection == null) return '';
    final names = mushafSurahNames(l10n);
    final text = <String>[
      for (final location in selection.locations)
        widget.page.ayahText(location) ?? '',
    ].where((part) => part.isNotEmpty).join(' ');
    final reference = selection.reference(
      (surah) => surah >= 1 && surah <= names.length ? names[surah - 1] : '',
    );
    return '$text\n\n$reference';
  }

  Future<void> _copy() async {
    final l10n = AppLocalizations.of(context);
    await Clipboard.setData(ClipboardData(text: _copiedText(l10n)));
    if (!mounted) return;
    KhatwaToast.show(context, title: l10n.ayahCopied);
  }

  Future<void> _share() async {
    final l10n = AppLocalizations.of(context);
    final selection = _selection;
    if (selection == null) return;
    KhatwaToast.show(context, title: l10n.readerSharePreparing);
    final names = mushafSurahNames(l10n);
    final reference = selection.reference(
      (surah) => surah >= 1 && surah <= names.length ? names[surah - 1] : '',
    );
    final file = await MushafAyahCard.render(
      glyphs: _selectionGlyphs(),
      fontFamily: QcfFontLoader.familyOf(widget.page.page),
      reference: reference,
      appName: l10n.appName,
      slogan: l10n.appTagline,
    );
    if (!mounted) return;
    if (file == null) {
      KhatwaToast.show(
        context,
        title: l10n.readerShareFailed,
        type: ToastType.error,
      );
      return;
    }
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'image/png')],
          subject: reference,
        ),
      );
    } on Object {
      if (!mounted) return;
      KhatwaToast.show(
        context,
        title: l10n.readerShareFailed,
        type: ToastType.error,
      );
    }
  }

  /// The selected ayahs as the page's own glyph stream.
  ///
  /// It is the page font's stream, verse-end medallions included, which is what
  /// makes the shared card read as the printed Quran rather than as a picture
  /// of some text.
  String _selectionGlyphs() {
    final selection = _selection;
    if (selection == null) return '';
    final parts = <String>[];
    for (final line in widget.page.lines) {
      for (final word in line.words) {
        if (!selection.contains(word.location)) continue;
        if (word.glyphs.isEmpty) continue;
        parts.add(word.glyphs);
      }
    }
    return parts.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final family = 'QCF_P${widget.page.page.toString().padLeft(3, '0')}';
    final lines = widget.page.lines;
    final palette = SelectionPalette(dark: dark);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final paperColour = dark ? _paperDark : _paper;
    return ColoredBox(
      color: paperColour,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final lineHeight = constraints.maxHeight / lines.length;
          final byHeight = lineHeight / 1.85;
          final byWidth = constraints.maxWidth / 17;
          final size = byHeight < byWidth ? byHeight : byWidth;
          return Directionality(
            textDirection: TextDirection.rtl,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _handleTap,
              onDoubleTapDown: (details) => _pendingTap = details.localPosition,
              onDoubleTap: () {
                final at = _pendingTap;
                _pendingTap = null;
                if (at != null) _handleDoubleTap(at);
              },
              child: Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: <Widget>[
                  // What is shared: the paper and the printed lines, and never
                  // the selection's own bar, which is a sibling above it.
                  RepaintBoundary(
                    key: widget.captureKey,
                    child: ColoredBox(
                      color: paperColour,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Column(
                          children: <Widget>[
                            for (var i = 0; i < lines.length; i++)
                              SizedBox(
                                height: lineHeight,
                                child: _line(
                                  lines[i],
                                  family,
                                  size,
                                  dark,
                                  _lineFirst[i],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  ..._bookmarkRibbons(palette),
                  ..._selectionOverlay(palette),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _line(
    QcfLine line,
    String family,
    double size,
    bool dark,
    int firstWord,
  ) {
    final ink = dark ? _inkDark : _ink;
    switch (line.type) {
      case QcfLineType.header:
        return _HeaderBand(surah: line.surah ?? 1, size: size, dark: dark);
      case QcfLineType.basmala:
        return Center(
          child: Text(
            'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'IBM Plex Sans Arabic',
              fontSize: size * 0.8,
              color: ink,
            ),
          ),
        );
      case QcfLineType.text:
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (var i = 0; i < line.words.length; i++)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: size * 0.06),
                  child: Text(
                    line.words[i].glyphs,
                    key: _keyFor(firstWord + i),
                    maxLines: 1,
                    softWrap: false,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontFamily: family,
                      fontSize: size,
                      height: 1,
                      color: ink,
                    ),
                  ),
                ),
            ],
          ),
        );
    }
  }

  Key? _keyFor(int index) =>
      index >= 0 && index < _keys.length ? _keys[index] : null;

  /// A slim emerald ribbon in the margin beside every bookmarked ayah's line.
  ///
  /// It sits in the page's own padding, never over a word — a mark that hid the
  /// text it marks would be worse than no mark at all.
  List<Widget> _bookmarkRibbons(SelectionPalette palette) {
    if (widget.bookmarkedAyahs.isEmpty || _rects.isEmpty) {
      return const <Widget>[];
    }
    final seen = <String>{};
    final ribbons = <Widget>[];
    for (var i = 0; i < _keys.length; i++) {
      final ayah = _ayahOf[i];
      if (!widget.bookmarkedAyahs.contains(ayah) || !seen.add(ayah)) continue;
      final rect = _rects[i];
      if (rect.isEmpty) continue;
      ribbons.add(
        Positioned(
          left: 0.5,
          top: rect.top,
          width: 3.5,
          height: rect.height + 4,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      );
    }
    return ribbons;
  }

  /// The wash under the selected words, the two handles and the bar.
  List<Widget> _selectionOverlay(SelectionPalette palette) {
    final selection = _selection;
    if (selection == null || _rects.isEmpty) return const <Widget>[];
    final byLine = <int, Rect>{};
    var first = -1;
    var last = -1;
    for (var i = 0; i < _keys.length; i++) {
      if (!selection.contains(_ayahOf[i])) continue;
      final rect = _rects[i];
      if (rect.isEmpty) continue;
      if (first < 0) first = i;
      last = i;
      final line = _lineOf[i];
      final existing = byLine[line];
      byLine[line] = existing == null ? rect : existing.expandToInclude(rect);
    }
    if (first < 0 || last < 0 || byLine.isEmpty) return const <Widget>[];

    final union = byLine.values.fold<Rect>(
      byLine.values.first,
      (acc, rect) => acc.expandToInclude(rect),
    );
    final firstRect = _rects[first];
    final lastRect = _rects[last];

    final l10n = AppLocalizations.of(context);
    final names = mushafSurahNames(l10n);
    final label = switch (selection.count) {
      1 => l10n.ayahCountOne,
      2 => l10n.ayahCountTwo,
      final count => l10n.ayahsCount(count),
    };
    final reference = selection.reference(
      (surah) => surah >= 1 && surah <= names.length ? names[surah - 1] : '',
    );

    final above = union.top > _barGuess + 16;
    final barTop = above
        ? (union.top - _barGuess - 10).clamp(4.0, double.infinity)
        : union.bottom + 10;

    return <Widget>[
      for (final rect in byLine.values)
        Positioned(
          left: rect.left - 3,
          top: rect.top - 2,
          width: rect.width + 6,
          height: rect.height + 4,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.wash,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
      Positioned(
        left: firstRect.right - AyahSelectionHandle.hitSize / 2,
        top: firstRect.top - AyahSelectionHandle.hitSize / 2,
        child: AyahSelectionHandle(
          palette: palette,
          dragging: _dragging && _draggingStart == true,
          onDragStart: () => setState(() {
            _dragging = true;
            _draggingStart = true;
          }),
          onDragUpdate: (global) => _dragHandle(start: true, global: global),
          onDragEnd: () => setState(() {
            _dragging = false;
            _draggingStart = null;
          }),
        ),
      ),
      Positioned(
        left: lastRect.left - AyahSelectionHandle.hitSize / 2,
        top: lastRect.bottom - AyahSelectionHandle.hitSize / 2,
        child: AyahSelectionHandle(
          palette: palette,
          dragging: _dragging && _draggingStart == false,
          onDragStart: () => setState(() {
            _dragging = true;
            _draggingStart = false;
          }),
          onDragUpdate: (global) => _dragHandle(start: false, global: global),
          onDragEnd: () => setState(() {
            _dragging = false;
            _draggingStart = null;
          }),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: barTop,
        child: Center(
          child: AyahSelectionBar(
            palette: palette,
            label: label,
            reference: reference,
            actions: <AyahSelectionAction>[
              AyahSelectionAction(
                icon: Lu.bookOpen,
                label: l10n.tafsirAction,
                onTap: () => unawaited(
                  showTafsirSheet(
                    context,
                    locations: selection.locations,
                    page: widget.page.page,
                  ),
                ),
              ),
              AyahSelectionAction(
                icon: Lu.copy,
                label: l10n.copy,
                onTap: () => unawaited(_copy()),
              ),
              AyahSelectionAction(
                icon: Lu.share2,
                label: l10n.share,
                onTap: () => unawaited(_share()),
              ),
              AyahSelectionAction(
                icon: selection.locations.every(widget.bookmarkedAyahs.contains)
                    ? Lu.bookMarked
                    : Lu.bookmark,
                label: l10n.ayahBookmark,
                onTap: () => widget.onToggleBookmark(selection.locations),
              ),
              AyahSelectionAction(
                icon: Lu.x,
                label: l10n.close,
                onTap: _clearSelection,
              ),
            ],
          ),
        ),
      ),
    ];
  }
}

/// The slim ornamental band that carries the surah name.
class _HeaderBand extends StatelessWidget {
  const _HeaderBand({
    required this.surah,
    required this.size,
    required this.dark,
  });

  final int surah;
  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final names = mushafSurahNames(l10n);
    final name = surah >= 1 && surah <= names.length ? names[surah - 1] : '';
    final gold = dark ? const Color(0xFFC08A2E) : const Color(0xFF8A6A2F);
    final ground = dark ? const Color(0xFF16261F) : const Color(0xFFF3E9D2);
    final cartouche = dark ? const Color(0xFF0F1D18) : const Color(0xFFFBF3DF);
    return Center(
      child: Container(
        height: size * 1.55,
        margin: EdgeInsets.symmetric(horizontal: size * 0.5),
        padding: EdgeInsets.symmetric(horizontal: size * 0.4),
        decoration: BoxDecoration(
          color: ground,
          border: Border.all(color: gold, width: 1.1),
          borderRadius: BorderRadius.circular(size * 0.18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _knot(gold, size),
            SizedBox(width: size * 0.35),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: size * 0.55,
                vertical: size * 0.12,
              ),
              decoration: BoxDecoration(
                color: cartouche,
                border: Border.all(color: gold, width: 0.9),
                borderRadius: BorderRadius.circular(size * 0.12),
              ),
              child: Text(
                name,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'IBM Plex Sans Arabic',
                  fontSize: size * 0.72,
                  fontWeight: FontWeight.w600,
                  color: dark ? _inkDark : _ink,
                ),
              ),
            ),
            SizedBox(width: size * 0.35),
            _knot(gold, size),
          ],
        ),
      ),
    );
  }

  /// A small interlaced knot at each end of the band — never a diamond.
  Widget _knot(Color gold, double size) => SizedBox(
    width: size * 0.9,
    height: size * 0.9,
    child: CustomPaint(painter: _KnotPainter(gold)),
  );
}

class _KnotPainter extends CustomPainter {
  const _KnotPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round;
    final r = size.shortestSide;
    canvas
      ..drawCircle(Offset(r * 0.5, r * 0.5), r * 0.42, paint)
      ..drawArc(
        Rect.fromCircle(center: Offset(r * 0.5, r * 0.5), radius: r * 0.24),
        0.4,
        4.7,
        false,
        paint,
      );
  }

  @override
  bool shouldRepaint(_KnotPainter old) => old.color != color;
}
