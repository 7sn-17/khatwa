import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/ayah_selection.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/qcf_page_render.dart';
import 'package:khatwa/features/mushaf/presentation/share_ayah_card.dart';
import 'package:khatwa/features/mushaf/presentation/tafsir_sheet.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

export 'package:khatwa/features/mushaf/presentation/qcf_page_render.dart'
    show
        QcfPageImages,
        QcfPageRender,
        QcfPageRenderCache,
        QcfPageRenderKey,
        prepareQcfPageRender,
        qcfScriptSize,
        renderQcfPage,
        warmQcfPagePicture;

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
/// * **two taps on an ayah** — selects that whole ayah and raises the bar. The
///   owner asked for selection to take two taps (2026-12-17), after a single
///   tap proved too eager to select while reading: a page is turned and the
///   chrome is raised far more often than an ayah is marked.
/// * **one tap** — dismisses an open selection, otherwise [onSingleTap] (the
///   reader's chrome toggle). On a word it waits out the double-tap window,
///   because that is where a selection can begin; on the page's own paper it
///   answers at once.
/// * **two taps on the page's paper** (no word under the finger) — the reader's
///   fit ↔ zoomed toggle.
/// * **a drag that starts on a handle** moves that handle; every other
///   one-finger drag belongs to the native PageView pager, while two-finger
///   pinch/pan is handled by the separate zoom layer above it.
class QcfPageView extends ConsumerStatefulWidget {
  /// Creates a page view for [page] (1..604).
  const QcfPageView({
    required this.page,
    required this.wirdPages,
    required this.transform,
    required this.onSingleTap,
    required this.onToggleZoom,
    required this.onSelect,
    required this.onListen,
    this.seed,
    this.cursor,
    this.captureKey,
    this.renderCache,
    this.dragging,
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

  /// The reader's fit ↔ zoomed toggle (a double tap).
  final VoidCallback onToggleZoom;

  /// An ayah has just been selected by a tap.
  final VoidCallback onSelect;

  /// The member asked to hear the given locations, starting at the first.
  final ValueChanged<List<String>> onListen;

  /// What is being recited right now, if anything.
  final ValueListenable<RecitationCursor?>? cursor;

  /// An ayah to select as soon as this page is ready, e.g. a search hit.
  final QcfSeed? seed;

  /// The boundary the reader captures when it shares this page.
  final GlobalKey? captureKey;

  /// The reader's prepared-page cache. Standalone uses own cache.
  final QcfPageRenderCache? renderCache;

  /// True while the member is turning pages; no build/font/render work starts
  /// during that window.
  final ValueListenable<bool>? dragging;

  @override
  ConsumerState<QcfPageView> createState() => _QcfPageViewState();
}

class _QcfPageViewState extends ConsumerState<QcfPageView> {
  Future<_PageReady>? _future;
  Timer? _slowTimer;
  bool _slow = false;
  bool _pendingBegin = false;
  bool _renderDeferred = false;
  QcfPageRenderKey? _pendingRenderKey;
  int _renderGeneration = 0;
  QcfPageRenderCache? _ownedCache;

  /// The recitation's word offset: how many words of the ayah being recited are
  /// printed on an earlier page.
  int _wordOffset = 0;
  String? _offsetFor;

  QcfPageRenderCache get _cache =>
      widget.renderCache ?? (_ownedCache ??= QcfPageRenderCache());

  bool get _dragging => widget.dragging?.value ?? false;

  @override
  void initState() {
    super.initState();
    widget.dragging?.addListener(_onDraggingChanged);
    unawaited(QcfPageImages.load());
    _begin();
    widget.cursor?.addListener(_onCursor);
    _onCursor();
  }

  @override
  void didUpdateWidget(covariant QcfPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      _renderGeneration++;
      _pendingRenderKey = null;
      _renderDeferred = false;
      _pendingBegin = false;
      _begin();
      _offsetFor = null;
      _wordOffset = 0;
      _onCursor();
    }
    if (oldWidget.cursor != widget.cursor) {
      oldWidget.cursor?.removeListener(_onCursor);
      widget.cursor?.addListener(_onCursor);
      _offsetFor = null;
      _onCursor();
    }
    if (oldWidget.dragging != widget.dragging) {
      oldWidget.dragging?.removeListener(_onDraggingChanged);
      widget.dragging?.addListener(_onDraggingChanged);
    }
  }

  @override
  void dispose() {
    widget.dragging?.removeListener(_onDraggingChanged);
    widget.cursor?.removeListener(_onCursor);
    _slowTimer?.cancel();
    _ownedCache?.close();
    super.dispose();
  }

  void _onDraggingChanged() {
    if (_dragging) return;
    if (_pendingBegin) {
      _pendingBegin = false;
      _begin();
      if (mounted) setState(() {});
    }
    if (_renderDeferred) {
      _renderDeferred = false;
      _pendingRenderKey = null;
      if (mounted) setState(() {});
    }
  }

  /// The recitation moved to another ayah: work out where its words sit on this
  /// page, so a split ayah's highlight still lands on the spoken word.
  void _onCursor() {
    final location = widget.cursor?.value?.location;
    if (location == null || location == _offsetFor) return;
    _offsetFor = location;
    unawaited(_resolveWordOffset(location));
  }

  Future<void> _resolveWordOffset(String location) async {
    final runtime = ref.read(qcfRuntimeProvider).value;
    if (runtime == null) return;
    final words = await runtime.data.ayahWords(location, nearPage: widget.page);
    if (!mounted || _offsetFor != location) return;
    var offset = 0;
    for (var i = 0; i < words.length; i++) {
      if (words[i].page == widget.page) {
        offset = i;
        break;
      }
    }
    if (offset != _wordOffset) setState(() => _wordOffset = offset);
  }

  void _begin() {
    _slowTimer?.cancel();
    _slowTimer = null;
    _slow = false;
    if (_dragging) {
      _pendingBegin = true;
      _future = null;
      return;
    }
    _pendingBegin = false;
    final runtime = ref.read(qcfRuntimeProvider).value;
    if (runtime == null) {
      _future = null;
      return;
    }
    final page = widget.page;
    if (runtime.data.pageIfLoaded(page) != null &&
        runtime.fonts.isLoaded(page)) {
      _future = null;
      return;
    }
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

  void _scheduleRender({
    required QcfPageRenderKey key,
    required QcfPage page,
    required ReaderTheme theme,
    required EdgeInsets viewPadding,
    required AppLocalizations l10n,
  }) {
    if (_pendingRenderKey == key) {
      if (_dragging) _renderDeferred = true;
      return;
    }
    _pendingRenderKey = key;
    _renderDeferred = false;
    if (_dragging) {
      _renderDeferred = true;
      return;
    }
    final generation = ++_renderGeneration;
    unawaited(
      _prepareRender(
        key: key,
        page: page,
        theme: theme,
        viewPadding: viewPadding,
        l10n: l10n,
        generation: generation,
      ),
    );
  }

  Future<void> _prepareRender({
    required QcfPageRenderKey key,
    required QcfPage page,
    required ReaderTheme theme,
    required EdgeInsets viewPadding,
    required AppLocalizations l10n,
    required int generation,
  }) async {
    try {
      final render = await _cache.prepare(
        key,
        () => prepareQcfPageRender(
          key: key,
          page: page,
          theme: theme,
          viewPadding: viewPadding,
          l10n: l10n,
          isCancelled: () =>
              !mounted || generation != _renderGeneration || _dragging,
        ),
      );
      if (!mounted || generation != _renderGeneration) return;
      if (render == null) {
        _renderDeferred = true;
        return;
      }
      if (mounted) setState(() {});
    } on Object {
      // Leave the loading state; a later page/theme change retries.
    }
  }

  Widget _ready(
    BuildContext context,
    QcfPage page,
    ReaderTheme theme,
    Set<String> bookmarked,
  ) {
    final l10n = AppLocalizations.of(context);
    final localeName = Localizations.localeOf(context).toString();
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final viewPadding = MediaQuery.viewPaddingOf(context);
        final key = QcfPageRenderKey(
          page: widget.page,
          themeId: theme.id,
          width: size.width,
          height: size.height,
          safeTop: viewPadding.top,
          safeBottom: viewPadding.bottom,
          localeName: localeName,
        );
        final render = _cache.get(key);
        if (render != null) {
          return QcfPageBody(
            page: page,
            render: render,
            theme: theme,
            transform: widget.transform,
            onSingleTap: widget.onSingleTap,
            onToggleZoom: widget.onToggleZoom,
            onSelect: widget.onSelect,
            onListen: widget.onListen,
            cursor: widget.cursor,
            wordOffset: _wordOffset,
            seed: widget.seed,
            captureKey: widget.captureKey,
            bookmarkedAyahs: bookmarked,
            onToggleBookmark: (locations) =>
                unawaited(_toggleBookmark(locations)),
          );
        }
        _scheduleRender(
          key: key,
          page: page,
          theme: theme,
          viewPadding: viewPadding,
          l10n: l10n,
        );
        return _QcfPageLoading(slow: _slow, theme: theme);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final runtime = ref.watch(qcfRuntimeProvider).value;
    final bookmarked = ref.watch(mushafAyahBookmarksProvider).toSet();
    final theme = resolveReaderTheme(
      ref.watch(readerThemeControllerProvider),
      Theme.of(context).brightness,
    );
    if (runtime == null) {
      return _QcfPageLoading(slow: false, theme: theme);
    }
    if (_future == null) _begin();
    final cached = runtime.data.pageIfLoaded(widget.page);
    if (cached != null && runtime.fonts.isLoaded(widget.page)) {
      return _ready(context, cached, theme, bookmarked);
    }
    return FutureBuilder<_PageReady>(
      future: _future,
      builder: (context, snapshot) {
        final ready = snapshot.data;
        if (ready == null || !ready.fontLoaded) {
          return _QcfPageLoading(slow: _slow, theme: theme);
        }
        return _ready(context, ready.page, theme, bookmarked);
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
  const _QcfPageLoading({required this.slow, required this.theme});

  final bool slow;
  final ReaderTheme theme;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ink = theme.ink;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: theme.bg,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            KhatwaSpinner(color: ink, size: 24),
            const SizedBox(height: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (slow) ...<Widget>[
                  Icon(Icons.wifi_off, size: 18, color: ink),
                  const SizedBox(width: 6),
                ],
                Text(
                  l10n.mushafPageLoading,
                  style: TextStyle(
                    fontFamily: 'IBM Plex Sans Arabic',
                    fontSize: 14,
                    color: ink.withValues(alpha: 0.8),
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
///
/// Public so the selection and the page frame can be tested against the real
/// printed pack without a whole reader around them.
class QcfPageBody extends StatefulWidget {
  /// Creates one printed page.
  const QcfPageBody({
    required this.page,
    required this.transform,
    required this.onSingleTap,
    required this.onToggleZoom,
    required this.onSelect,
    required this.onListen,
    required this.bookmarkedAyahs,
    required this.onToggleBookmark,
    this.render,
    this.cursor,
    this.wordOffset = 0,
    this.seed,
    this.captureKey,
    this.theme,
    super.key,
  });

  /// The page's lines, from the bundled pack.
  final QcfPage page;

  /// The prepared single drawing and measured word rectangles. When null
  /// (standalone page tests) the body prepares a synchronous fallback.
  final QcfPageRender? render;

  /// The reader-only theme; null follows the app's brightness.
  final ReaderTheme? theme;

  /// The viewer's own matrix, so a tap can tell fit from zoomed.
  final TransformationController transform;

  /// A tap on the page's margins that no selection consumed.
  final VoidCallback onSingleTap;

  /// The reader's fit ↔ zoomed toggle (a double tap).
  final VoidCallback onToggleZoom;

  /// An ayah has just been selected by a tap.
  final VoidCallback onSelect;

  /// The member asked to hear the given locations, starting at the first.
  final ValueChanged<List<String>> onListen;

  /// What is being recited right now, if anything.
  final ValueListenable<RecitationCursor?>? cursor;

  /// How many of the recited ayah's words precede this page.
  final int wordOffset;

  /// An ayah to select as soon as the page is measured.
  final QcfSeed? seed;

  /// The boundary the reader captures when it shares this page.
  final GlobalKey? captureKey;

  /// The ayah locations saved on this device, so their lines carry a ribbon.
  final Set<String> bookmarkedAyahs;

  /// Marks (or clears) the selected ayahs.
  final ValueChanged<List<String>> onToggleBookmark;

  @override
  State<QcfPageBody> createState() => QcfPageBodyState();
}

/// Public so selection tests can read the prepared word rectangles.
class QcfPageBodyState extends State<QcfPageBody> {
  /// A rough height of the floating bar, used to choose above or below before
  /// the bar has been laid out (it is a constant in practice).
  static const double _barGuess = 54;

  /// How close to a word a finger may be and still pick it.
  static const double _tapSlop = 30;

  final GlobalKey _stackKey = GlobalKey();

  /// The prepared drawing currently bound to this body.
  QcfPageRender? _render;
  QcfPageRender? _localRender;
  QcfPageRender? _widgetRender;

  /// The ayah each drawn word belongs to, parallel to [_rects].
  List<String> _ayahOf = <String>[];

  /// The drawn line each word sits on, parallel to [_rects].
  List<int> _lineOf = <int>[];

  /// Each drawn word's index inside its own ayah, parallel to [_rects]; -1 for
  /// the verse-end medallion, which is not a word the voice recites.
  List<int> _wordIndexOf = <int>[];

  /// The distinct ayahs drawn on the page, in reading order.
  List<String> _ayahs = <String>[];

  /// Each word's rectangle, in this page's own coordinates, computed once
  /// while preparing the page drawing.
  List<Rect> _rects = <Rect>[];

  /// The prepared word rectangles, for selection tests.
  List<Rect> get debugWordRects => _rects;

  /// The prepared page render, for tests.
  QcfPageRender? get debugRender => _render;

  /// The selection, as its own listenable.
  final ValueNotifier<AyahSelection?> _selectionNotifier =
      ValueNotifier<AyahSelection?>(null);

  AyahSelection? get _selection => _selectionNotifier.value;

  /// The end of the selection that stays put for the whole gesture.
  String? _dragAnchor;

  bool _dragging = false;
  bool _draggingStart = false;
  Offset? _dragLastGlobal;
  QcfSeed? _pendingSeed;

  /// The previous tap, and the window in which a second one is a double tap.
  Offset? _lastTapAt;

  /// Where a tap is waiting out the double-tap window before it answers.
  Offset? _pendingTapAt;
  Timer? _doubleTapTimer;

  static const Duration _doubleTapWindow = Duration(milliseconds: 260);
  static const double _doubleTapSlop = 30;

  @override
  void initState() {
    super.initState();
    _pendingSeed = widget.seed;
    final provided = widget.render;
    if (provided != null) {
      provided.retain();
      _widgetRender = provided;
    }
  }

  @override
  void dispose() {
    _doubleTapTimer?.cancel();
    _selectionNotifier.dispose();
    _widgetRender?.release();
    _widgetRender = null;
    _localRender?.release();
    _localRender = null;
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant QcfPageBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.render != widget.render) {
      _widgetRender?.release();
      _widgetRender = null;
      final provided = widget.render;
      if (provided != null) {
        provided.retain();
        _widgetRender = provided;
      }
    }
    if (!identical(oldWidget.page, widget.page) ||
        oldWidget.page.page != widget.page.page) {
      _selectionNotifier.value = null;
      _render = null;
      _rects = <Rect>[];
      _ayahOf = <String>[];
      _lineOf = <int>[];
      _wordIndexOf = <int>[];
      _ayahs = <String>[];
      _dragging = false;
      _dragAnchor = null;
      _lastTapAt = null;
      _pendingTapAt = null;
      _doubleTapTimer?.cancel();
      _pendingSeed = widget.seed;
      return;
    }
    if (widget.seed != null && !identical(widget.seed, oldWidget.seed)) {
      _pendingSeed = widget.seed;
      _applySeed(inBuild: true);
    }
  }

  void _bindRender(QcfPageRender render) {
    if (identical(_render, render)) return;
    _render = render;
    _rects = render.wordRects;
    _ayahOf = render.ayahOf;
    _lineOf = render.lineOf;
    _wordIndexOf = render.wordIndexOf;
    _ayahs = render.ayahs;
    if (_pendingSeed != null) _applySeed(inBuild: true);
  }

  QcfPageRender _localFor(
    Size size,
    EdgeInsets viewPadding,
    ReaderTheme theme,
    AppLocalizations l10n,
    String localeName,
  ) {
    final key = QcfPageRenderKey(
      page: widget.page.page,
      themeId: theme.id,
      width: size.width,
      height: size.height,
      safeTop: viewPadding.top,
      safeBottom: viewPadding.bottom,
      localeName: localeName,
    );
    final existing = _localRender;
    if (existing != null && existing.key == key) return existing;
    existing?.release();
    final next = renderQcfPage(
      key: key,
      page: widget.page,
      theme: theme,
      viewPadding: viewPadding,
      l10n: l10n,
    );
    _localRender = next;
    return next;
  }

  /// Selects a location handed in from outside (a search hit) once the page
  /// has been prepared. Applied once, by the page that prints it.
  void _applySeed({bool inBuild = false}) {
    final seed = _pendingSeed;
    if (seed == null) return;
    _pendingSeed = null;
    if (!_ayahs.contains(seed.location)) return;
    _selectionNotifier.value = AyahSelection.single(seed.location);
    if (!inBuild) setState(() {});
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

  /// How far [point] is from [rect], counting the line before the word.
  ///
  /// The vertical gap is weighted fully and the horizontal one by a third: a
  /// finger dragged down the page must move the end to the ayah **under it**,
  /// never to whichever word happens to be nearest in a straight line across
  /// the gutter. A tap inside a word still has both, and still answers zero.
  static double _distanceTo(Rect rect, Offset point) {
    final dx = point.dx < rect.left
        ? rect.left - point.dx
        : (point.dx > rect.right ? point.dx - rect.right : 0);
    final dy = point.dy < rect.top
        ? rect.top - point.dy
        : (point.dy > rect.bottom ? point.dy - rect.bottom : 0);
    return math.sqrt(dx * dx * 0.09 + dy * dy);
  }

  /// Finds the ayah the finger is over for a selection drag.
  ///
  /// Selection is ayah-level, so a finger anywhere across an ayah's own span
  /// on a line — its words, the spaces between them, or its verse-end
  /// medallion — already reaches that whole ayah; the member does not have to
  /// land on one exact word or marker. The vertical band gives each line a
  /// generous half-line reach, and when the finger is in blank space between
  /// lines the nearest ayah span wins. Crossing half of an ayah is therefore
  /// enough to include it, and the final pointer position is committed on
  /// release.
  String? _ayahAt(Offset point) {
    if (_rects.isEmpty) return null;
    final spans = <({String ayah, Rect rect})>[];
    var i = 0;
    while (i < _rects.length) {
      final rect = _rects[i];
      if (rect.isEmpty) {
        i++;
        continue;
      }
      final ayah = _ayahOf[i];
      final line = _lineOf[i];
      var union = rect;
      var j = i + 1;
      while (j < _rects.length && _lineOf[j] == line && _ayahOf[j] == ayah) {
        if (!_rects[j].isEmpty) union = union.expandToInclude(_rects[j]);
        j++;
      }
      spans.add((ayah: ayah, rect: union));
      i = j;
    }
    if (spans.isEmpty) return null;
    for (final span in spans) {
      final rect = span.rect;
      final band = rect.height * 0.35;
      final hit = Rect.fromLTRB(
        rect.left - 8,
        rect.top - band,
        rect.right + 8,
        rect.bottom + band,
      );
      if (hit.contains(point)) return span.ayah;
    }
    var bestAyah = spans.first.ayah;
    var bestDistance = double.infinity;
    for (final span in spans) {
      final distance = _distanceTo(span.rect, point);
      if (distance < bestDistance) {
        bestDistance = distance;
        bestAyah = span.ayah;
      }
    }
    return bestAyah;
  }

  /// Moves one end of the selection, with the other end held exactly where it
  /// was when the gesture began.
  ///
  /// The unit is the ayah — a glyph means nothing outside its own page font, so
  /// a selection can never be a character range — and the moving end snaps to
  /// the whole ayah span under the finger. Crossing the anchor flips the range
  /// without moving the anchor, so nothing ever jumps to the other side of
  /// the page.
  void _dragHandle({required bool start, required Offset global}) {
    final anchor = _dragAnchor;
    final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (anchor == null || stack == null) return;
    _dragLastGlobal = global;
    final targetLocation = _ayahAt(stack.globalToLocal(global));
    if (targetLocation == null) return;
    final target = _ayahs.indexOf(targetLocation);
    final fixed = _ayahs.indexOf(anchor);
    if (target < 0 || fixed < 0) return;
    final lo = target < fixed ? target : fixed;
    final hi = target < fixed ? fixed : target;
    final next = AyahSelection(<String>[
      for (var i = lo; i <= hi; i++) _ayahs[i],
    ]);
    if (next != _selection) _selectionNotifier.value = next;
  }

  /// Takes hold of one end: the other end becomes the gesture's anchor.
  void _startDrag({required bool start}) {
    final selection = _selection;
    if (selection == null) return;
    _dragAnchor = start ? selection.last : selection.first;
    _dragLastGlobal = null;
    setState(() {
      _dragging = true;
      _draggingStart = start;
    });
  }

  void _endDrag() {
    if (!_dragging) return;
    final last = _dragLastGlobal;
    if (last != null) _dragHandle(start: _draggingStart, global: last);
    _dragLastGlobal = null;
    setState(() {
      _dragging = false;
      _dragAnchor = null;
    });
  }

  void _clearSelection() {
    if (_selection == null) return;
    _selectionNotifier.value = null;
  }

  /// One tap, resolved by where it landed.
  ///
  /// **Two taps on an ayah select it** (owner, 2026-12-17): a single tap while
  /// reading selects far too eagerly, and a page is turned — or the chrome
  /// raised — much more often than an ayah is marked. One tap therefore means
  /// «dismiss, or chrome», and only waits out the double-tap window when it
  /// lands on a word, which is the one place a second tap can mean something.
  /// Two taps on the page's own paper keep the fit ↔ zoomed toggle.
  ///
  /// The tap is still detected here rather than through Flutter's
  /// `onDoubleTap`, because registering that would delay *every* tap by its
  /// timeout — including the ones on paper, which have no second meaning at
  /// all — and because a zoomed page must hand its drag to the viewer.
  void _handleTapUp(TapUpDetails details) {
    final at = details.localPosition;
    final lastAt = _lastTapAt;
    final isDouble = lastAt != null && (lastAt - at).distance < _doubleTapSlop;
    _doubleTapTimer?.cancel();
    _doubleTapTimer = null;

    if (isDouble) {
      _lastTapAt = null;
      _pendingTapAt = null;
      final index = _wordAt(at);
      if (index == null) {
        // Two taps on the page's own paper, where no word can be meant.
        _clearSelection();
        widget.onToggleZoom();
        return;
      }
      final location = _ayahOf[index];
      final current = _selection;
      // Tapping the ayah that is already the selection keeps it: a tap is not
      // a toggle, and losing the mark to a second tap would be a bug.
      if (current == null || current.count != 1 || current.first != location) {
        _selectionNotifier.value = AyahSelection.single(location);
        widget.onSelect();
      }
      return;
    }

    _lastTapAt = at;
    // Whatever this tap will mean, it waits the window out: on a word it may
    // become a selection, on the page's paper it may become a zoom, and acting
    // on the first tap would flash the chrome on the way to either.
    _pendingTapAt = at;
    _doubleTapTimer = Timer(_doubleTapWindow, () {
      _lastTapAt = null;
      final pending = _pendingTapAt;
      _pendingTapAt = null;
      if (pending == null || !mounted) return;
      _answerSingleTap();
    });
  }

  /// What one tap means, once it is certain no second tap is coming: a tap
  /// dismisses an open selection, otherwise it toggles the reader's chrome.
  void _answerSingleTap() {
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
    final readerTheme =
        widget.theme ?? readerThemeForBrightness(Theme.of(context).brightness);
    final file = await MushafAyahCard.render(
      glyphs: _selectionGlyphs(),
      fontFamily: QcfFontLoader.familyOf(widget.page.page),
      reference: reference,
      theme: readerTheme,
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
        ShareParams(files: <XFile>[XFile(file.path, mimeType: 'image/png')]),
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
    final theme =
        widget.theme ?? readerThemeForBrightness(Theme.of(context).brightness);
    final palette = SelectionPalette.fromTheme(theme);
    final paperGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: theme.bg,
    );
    Widget content(QcfPageRender render) {
      _bindRender(render);
      return Directionality(
        textDirection: TextDirection.rtl,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _handleTapUp,
          child: Stack(
            key: _stackKey,
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: <Widget>[
              RepaintBoundary(
                key: widget.captureKey,
                child: CustomPaint(painter: _QcfPagePainter(render)),
              ),
              ..._bookmarkRibbons(palette),
              Positioned.fill(
                child: ValueListenableBuilder<AyahSelection?>(
                  valueListenable: _selectionNotifier,
                  builder: (context, selection, _) => Stack(
                    clipBehavior: Clip.none,
                    children: _selectionOverlay(selection, palette),
                  ),
                ),
              ),
              if (widget.cursor != null)
                ValueListenableBuilder<RecitationCursor?>(
                  valueListenable: widget.cursor!,
                  builder: (context, cursor, _) =>
                      _recitationLayer(cursor, palette),
                ),
            ],
          ),
        ),
      );
    }

    final provided = widget.render;
    if (provided != null) return content(provided);
    return LayoutBuilder(
      builder: (context, constraints) {
        final l10n = AppLocalizations.of(context);
        final localeName = Localizations.localeOf(context).toString();
        final render = _localFor(
          constraints.biggest,
          MediaQuery.viewPaddingOf(context),
          theme,
          l10n,
          localeName,
        );
        return DecoratedBox(
          decoration: BoxDecoration(gradient: paperGradient),
          child: content(render),
        );
      },
    );
  }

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
    for (var i = 0; i < _rects.length; i++) {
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

  /// The wash under the word (or ayah) being recited.
  ///
  /// Nothing else is drawn: the sound is the message, and the mark is only
  /// there to let the eye follow it. A reciter the source carries no word
  /// timings for washes the whole ayah instead, which is the same widget with
  /// `word == null` — never a guessed word.
  Widget _recitationLayer(RecitationCursor? cursor, SelectionPalette palette) {
    if (cursor == null || _rects.isEmpty) return const SizedBox.shrink();
    final marks = <Widget>[];
    final word = cursor.word;
    if (word == null) {
      // An ayah-by-ayah reciter marks the whole ayah as one continuous wash
      // per line, never as separate boxes around each word.
      final byLine = <int, Rect>{};
      for (var i = 0; i < _rects.length; i++) {
        if (_ayahOf[i] != cursor.location) continue;
        final rect = _rects[i];
        if (rect.isEmpty) continue;
        final line = _lineOf[i];
        final existing = byLine[line];
        byLine[line] = existing == null ? rect : existing.expandToInclude(rect);
      }
      for (final rect in byLine.values) {
        marks.add(
          Positioned(
            left: rect.left - 2,
            top: rect.top - 1.5,
            width: rect.width + 4,
            height: rect.height + 3,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.recitation,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        );
      }
    } else {
      for (var i = 0; i < _rects.length; i++) {
        if (_ayahOf[i] != cursor.location) continue;
        final index = _wordIndexOf[i];
        // The medallion has no spoken index, and a split ayah's words are
        // counted from the ayah's first word, not the page's.
        if (index < 0 || index + widget.wordOffset != word) continue;
        final rect = _rects[i];
        if (rect.isEmpty) continue;
        marks.add(
          Positioned(
            left: rect.left - 2,
            top: rect.top - 1.5,
            width: rect.width + 4,
            height: rect.height + 3,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.recitation,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        );
      }
    }
    if (marks.isEmpty) return const SizedBox.shrink();
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(clipBehavior: Clip.none, children: marks),
      ),
    );
  }

  /// The wash under the selected words, the two handles and the bar.
  List<Widget> _selectionOverlay(
    AyahSelection? selection,
    SelectionPalette palette,
  ) {
    if (selection == null || _rects.isEmpty) return const <Widget>[];
    final byLine = <int, Rect>{};
    var first = -1;
    var last = -1;
    for (var i = 0; i < _rects.length; i++) {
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
          dragging: _dragging && _draggingStart,
          onDragStart: () => _startDrag(start: true),
          onDragUpdate: (global) => _dragHandle(start: true, global: global),
          onDragEnd: _endDrag,
        ),
      ),
      Positioned(
        left: lastRect.left - AyahSelectionHandle.hitSize / 2,
        top: lastRect.bottom - AyahSelectionHandle.hitSize / 2,
        child: AyahSelectionHandle(
          palette: palette,
          dragging: _dragging && !_draggingStart,
          onDragStart: () => _startDrag(start: false),
          onDragUpdate: (global) => _dragHandle(start: false, global: global),
          onDragEnd: _endDrag,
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
                icon: Lu.volume2,
                label: l10n.listen,
                onTap: () {
                  // The mark has done its job: the recitation's own highlight
                  // takes over from here, and the member watches the page.
                  final locations = selection.locations;
                  _clearSelection();
                  widget.onListen(locations);
                },
              ),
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

class _QcfPagePainter extends CustomPainter {
  const _QcfPagePainter(this.render);

  final QcfPageRender render;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPicture(render.picture);
  }

  @override
  bool shouldRepaint(covariant _QcfPagePainter oldDelegate) =>
      !identical(oldDelegate.render, render);
}
