import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/ayah_selection.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/share_ayah_card.dart';
import 'package:khatwa/features/mushaf/presentation/surah_header_band.dart';
import 'package:khatwa/features/mushaf/presentation/tafsir_sheet.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// The cream of the printed page and the ink on it (light / dark).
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
    required this.onSelect,
    required this.onListen,
    this.seed,
    this.cursor,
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

  /// The reader's fit ↔ zoomed toggle (a double tap).
  final VoidCallback onToggleZoom;

  /// An ayah has just been selected by a tap.
  ///
  /// The reader uses it to take its own chrome out of the way, so the bar the
  /// selection raises is never tucked under the top bar.
  final VoidCallback onSelect;

  /// The member asked to hear the given locations, starting at the first.
  final ValueChanged<List<String>> onListen;

  /// What is being recited right now, if anything.
  ///
  /// A listenable rather than a value: the cursor moves with every word, and a
  /// page that rebuilt for each one would rebuild eighty text runs five times a
  /// second. Only the wash listens to it.
  final ValueListenable<RecitationCursor?>? cursor;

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

  /// The recitation's word offset: how many words of the ayah being recited are
  /// printed on an earlier page. Zero for the vast majority; non-zero for the
  /// few ayahs the mushaf splits across two pages, where the page's first word
  /// is not the ayah's first word.
  int _wordOffset = 0;
  String? _offsetFor;

  @override
  void initState() {
    super.initState();
    _begin();
    widget.cursor?.addListener(_onCursor);
    _onCursor();
  }

  @override
  void didUpdateWidget(covariant QcfPageView old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page) {
      _begin();
      _offsetFor = null;
      _wordOffset = 0;
      _onCursor();
    }
    if (old.cursor != widget.cursor) {
      old.cursor?.removeListener(_onCursor);
      widget.cursor?.addListener(_onCursor);
      _offsetFor = null;
      _onCursor();
    }
  }

  @override
  void dispose() {
    widget.cursor?.removeListener(_onCursor);
    _slowTimer?.cancel();
    super.dispose();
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
    _slow = false;
    final runtime = ref.read(qcfRuntimeProvider).value;
    if (runtime == null) {
      _future = null;
      return;
    }
    final page = widget.page;
    // A page whose pack entry and font are already in memory needs no sweep
    // hint or loading timer: it paints in this frame. Re-hinting every cached
    // page on every build put the downloader queue on the gesture path.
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
    Widget body(QcfPage page) => QcfPageBody(
      page: page,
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
      onToggleBookmark: (locations) => unawaited(_toggleBookmark(locations)),
    );
    // A page whose pack entry and font are already in memory — every
    // neighbour the reader has warmed — draws in this very frame. Routing it
    // through the future anyway cost a loading frame and a second full build
    // of the page, and for the page entering the pager's cache that second
    // build landed in the middle of the member's swipe.
    final cached = runtime.data.pageIfLoaded(widget.page);
    if (cached != null && runtime.fonts.isLoaded(widget.page)) {
      return body(cached);
    }
    return FutureBuilder<_PageReady>(
      future: _future,
      builder: (context, snapshot) {
        final ready = snapshot.data;
        if (ready == null || !ready.fontLoaded) {
          return _QcfPageLoading(slow: _slow, theme: theme);
        }
        return body(ready.page);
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
    this.cursor,
    this.wordOffset = 0,
    this.seed,
    this.captureKey,
    this.theme,
    super.key,
  });

  /// The page's lines, from the bundled pack.
  final QcfPage page;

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
  State<QcfPageBody> createState() => _QcfPageBodyState();
}

class _QcfPageBodyState extends State<QcfPageBody> {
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

  /// Each drawn word's index inside its own ayah, parallel to [_keys]; -1 for
  /// the verse-end medallion, which is not a word the voice recites.
  List<int> _wordIndexOf = <int>[];

  /// The distinct ayahs drawn on the page, in reading order.
  List<String> _ayahs = <String>[];

  /// Each word's rectangle, in this page's own coordinates, after layout.
  List<Rect> _rects = <Rect>[];

  /// The page size [_rects] was measured at. The rectangles only move when
  /// the page's own size does, so a rebuild at the same size — the chrome
  /// toggling, a bookmark landing — must not re-measure a hundred words.
  Size? _measuredSize;

  /// The selection, as its own listenable.
  ///
  /// A drag changes it on every pointer move, and a page that rebuilt for each
  /// one would rebuild the eighty text runs it is made of — which is exactly
  /// what made dragging feel like it was pulling the whole page along. Only the
  /// overlay listens, so a drag redraws a wash and two handles.
  final ValueNotifier<AyahSelection?> _selectionNotifier =
      ValueNotifier<AyahSelection?>(null);

  AyahSelection? get _selection => _selectionNotifier.value;

  /// The end of the selection that stays put for the whole gesture.
  ///
  /// Taken once, when the drag begins: re-deriving it from the selection being
  /// changed is what let both ends move at once.
  String? _dragAnchor;

  bool _dragging = false;
  bool _draggingStart = false;
  Offset? _dragLastGlobal;
  QcfSeed? _pendingSeed;

  /// The previous tap, and the window in which a second one is a double tap.
  ///
  /// Done here rather than with `onDoubleTap` on purpose: registering Flutter's
  /// double-tap recogniser delays **every** single tap by the double-tap
  /// timeout, and a tap that selects must answer at once. A timer closes the
  /// window, so the page keeps no notion of "now" of its own.
  Offset? _lastTapAt;

  /// Where a tap is waiting out the double-tap window before it answers.
  Offset? _pendingTapAt;
  Timer? _doubleTapTimer;

  /// How close in space two taps are one double tap, and how long they have.
  /// How long two taps may be apart and still count as one act.
  ///
  /// Short on purpose: every single tap waits this out before it answers (the
  /// chrome, a dismissal), so it is the length of a pause a member notices.
  static const Duration _doubleTapWindow = Duration(milliseconds: 260);
  static const double _doubleTapSlop = 30;

  @override
  void initState() {
    super.initState();
    _index();
    _pendingSeed = widget.seed;
  }

  @override
  void dispose() {
    _doubleTapTimer?.cancel();
    _selectionNotifier.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant QcfPageBody old) {
    super.didUpdateWidget(old);
    if (!identical(old.page, widget.page)) {
      _selectionNotifier.value = null;
      _rects = <Rect>[];
      _measuredSize = null;
      _dragging = false;
      _dragAnchor = null;
      _lastTapAt = null;
      _doubleTapTimer?.cancel();
      _index();
      _pendingSeed = widget.seed;
      return;
    }
    if (widget.seed != null && !identical(widget.seed, old.seed)) {
      _pendingSeed = widget.seed;
      // The page may already be built and measured (e.g. a bookmark on the
      // page being read): apply the seed at once instead of waiting for a
      // re-measure that will never come.
      _applySeed(inBuild: true);
    }
  }

  /// Flattens the page's words into the parallel lists a selection needs.
  void _index() {
    final keys = <GlobalKey>[];
    final ayahOf = <String>[];
    final lineOf = <int>[];
    final lineFirst = <int>[];
    final wordIndexOf = <int>[];
    final ayahs = <String>[];
    var line = 0;
    var currentAyah = '';
    var nextWord = 0;
    for (final printed in widget.page.lines) {
      lineFirst.add(keys.length);
      if (printed.isText) {
        for (final word in printed.words) {
          keys.add(GlobalKey());
          ayahOf.add(word.location);
          lineOf.add(line);
          if (word.location != currentAyah) {
            currentAyah = word.location;
            nextWord = 0;
          }
          // A verse-end medallion is never spoken, so it must not shift the
          // index the recitation's word timings count with.
          wordIndexOf.add(word.isVerseEnd ? -1 : nextWord++);
          if (!ayahs.contains(word.location)) ayahs.add(word.location);
        }
        line++;
      }
    }
    _keys = keys;
    _ayahOf = ayahOf;
    _lineOf = lineOf;
    _lineFirst = lineFirst;
    _wordIndexOf = wordIndexOf;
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
    if (rects.every((rect) => rect.isEmpty)) {
      // Nothing was laid out to measure yet: forget the size so the next
      // build tries again instead of trusting empty rectangles forever.
      _measuredSize = null;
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
    _selectionNotifier.value = AyahSelection.single(seed.location);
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
    final family = QcfFontLoader.familyOf(widget.page.page);
    final lines = widget.page.lines;
    final palette = SelectionPalette.fromTheme(theme);
    final paperGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: theme.bg,
    );
    return DecoratedBox(
      decoration: BoxDecoration(gradient: paperGradient),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Measure once per size, not once per build: this used to schedule
          // a hundred `localToGlobal` conversions after *every* build of
          // every cached page, including the rebuilds a page turn caused.
          if (_rects.isEmpty || _measuredSize != constraints.biggest) {
            _measuredSize = constraints.biggest;
            WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
          }
          // The system bars are the page's business only where its own print
          // sits: the paper still reaches the screen's edges, and the strips
          // keep clear of the status icons and the gesture bar (owner's report,
          // 2026-12-17).
          final view = MediaQuery.viewPaddingOf(context);
          final frame = _PageFrame.of(
            constraints,
            theme: theme,
            safeTop: view.top,
            safeBottom: view.bottom,
          );
          return Directionality(
            textDirection: TextDirection.rtl,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: _handleTapUp,
              child: Stack(
                // The one anchor every measured word is converted into. Without
                // it nothing on the page has a rectangle, and a tap can select
                // nothing at all.
                key: _stackKey,
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: <Widget>[
                  // What is shared: the paper, the two strips and the printed
                  // lines — never the selection's own bar, a sibling above it.
                  RepaintBoundary(
                    key: widget.captureKey,
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: paperGradient),
                      // The page fills the screen: the strips are the only
                      // thing outside the script (owner, 2026-12-16c — the
                      // margins and the hairline are gone).
                      child: Column(
                        children: <Widget>[
                          SizedBox(
                            // The strip itself plus the system bar it must
                            // clear: the paper still reaches the screen's edge,
                            // the print does not reach under the status icons.
                            height: frame.header + frame.safeTop,
                            child: Padding(
                              padding: EdgeInsets.only(top: frame.safeTop),
                              child: _topStrip(frame, theme),
                            ),
                          ),
                          Expanded(
                            // One script size across the whole mushaf, so a
                            // short page keeps it and sits as a centred block
                            // rather than eight lines stretched over the full
                            // height with voids between them.
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  for (var i = 0; i < lines.length; i++)
                                    SizedBox(
                                      height: frame.line,
                                      child: _line(
                                        lines[i],
                                        family,
                                        frame.size,
                                        theme,
                                        _lineFirst[i],
                                        frame.line,
                                        frame.bandSide,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          SizedBox(
                            height: frame.footer + frame.safeBottom,
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: frame.safeBottom,
                              ),
                              child: _bottomStrip(frame, theme),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ..._bookmarkRibbons(palette),
                  // The selection is its own listenable, and only this layer
                  // listens to it: a handle dragged across the page redraws the
                  // wash and the two handles, never the eighty text runs the
                  // page is made of. That is what makes the drag smooth.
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
        },
      ),
    );
  }

  /// The top of the page: the surah on the right, the juz opposite it.
  ///
  /// Each label carries a soft gradient underline in the reader theme's accent,
  /// and both are print furniture: they never grow with the system font.
  Widget _topStrip(_PageFrame frame, ReaderTheme theme) {
    final l10n = AppLocalizations.of(context);
    final names = mushafSurahNames(l10n);
    final surahs = widget.page.surahs;
    final first = surahs.isEmpty ? 1 : surahs.first;
    final juz = mushafJuzOfPage(widget.page.page);
    final surahText = l10n.mushafSurahName(
      first >= 1 && first <= names.length ? names[first - 1] : '',
    );
    final juzText = '${l10n.juz} ${arabicDigits(juz)}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: _PageHeaderLabel(
                text: surahText,
                style: frame.nameStyle,
                accent: theme.accent,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _PageHeaderLabel(
                text: juzText,
                style: frame.nameStyle,
                accent: theme.accent,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The bottom of the page: the page's own number, between two accent marks.
  Widget _bottomStrip(_PageFrame frame, ReaderTheme theme) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: <Widget>[
      _FooterMark(color: theme.accent),
      const SizedBox(width: 12),
      Text(
        arabicDigits(widget.page.page),
        maxLines: 1,
        textScaler: TextScaler.noScaling,
        style: frame.metaStyle,
      ),
      const SizedBox(width: 12),
      _FooterMark(color: theme.accent),
    ],
  );

  Widget _line(
    QcfLine line,
    String family,
    double size,
    ReaderTheme theme,
    int firstWord,
    double lineHeight,
    double bandSide,
  ) {
    final ink = theme.ink;
    switch (line.type) {
      case QcfLineType.header:
        // The approved artwork, with the surah's name in its own cartouche.
        // [bandSide] is the page's own side inset: the band keeps its shape and
        // shows whole instead of being cropped against the screen's edges.
        return SurahHeaderBand(
          surah: line.surah ?? 1,
          height: lineHeight,
          sideInset: bandSide,
          dark: theme.isDark,
        );
      case QcfLineType.basmala:
        // The basmala is the print's own mark, brought from the same
        // repository as the page fonts (`assets/images/basmala.png`, the
        // owner's instruction): a drawn one never sat right. It is a
        // grey-and-alpha image, so the page's own ink tints it and night mode
        // needs no second file.
        return Center(
          child: Image.asset(
            'assets/images/basmala.png',
            height: lineHeight * 0.58,
            color: ink,
            semanticLabel: 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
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
      for (var i = 0; i < _keys.length; i++) {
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
      for (var i = 0; i < _keys.length; i++) {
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

/// The one script size the whole mushaf is drawn at, for a page of [size].
///
/// The width is what caps the script: seventeen words are the widest line
/// the printed mushaf has, so a size that fits seventeen fits every line at
/// its own size, and no line is ever silently scaled down on its own. The
/// height is a full page's fifteen lines, always, so the eight-line openings
/// keep the size and sit as a centred block.
///
/// Public so the reader can warm a neighbour's glyphs at the size they will
/// actually be painted at (see [warmQcfPageGlyphs]) without a second copy of
/// the formula drifting away from the page's own.
double qcfScriptSize(Size size, {double safeTop = 0, double safeBottom = 0}) {
  final h = size.height;
  final header = math.max<double>(18, math.min<double>(30, h * 0.032));
  final footer = math.max<double>(16, math.min<double>(26, h * 0.028));
  final textH = math.max<double>(1, h - header - footer - safeTop - safeBottom);
  final byWidth = math.max<double>(1, size.width - 8) / 17;
  final byHeight = textH / (kQcfDefaultLines * 1.85);
  return math.max<double>(1, math.min<double>(byWidth, byHeight));
}

/// Rasterises [page]'s glyphs once, off screen, at the size and resolution
/// they will be painted at — and throws the picture away.
///
/// The pager builds and lays out its neighbours, but a viewport only
/// *paints* what is visible, so a neighbour's glyphs met the rasteriser for
/// the first time inside the member's first swipe: a whole page of a font
/// family the engine had never drawn, rasterised while the finger was
/// moving. That is the first-turn stutter — the page visibly redraws, then
/// every later movement is smooth because the glyphs are cached. Painting
/// the same words into a throw-away picture while the member is reading
/// fills the glyph cache ahead of the swipe instead.
///
/// The caller owns the timing (idle, after a settle) and must have loaded
/// the page's font already: a glyph is meaningless in any other family, so
/// warming before the font lands would cache the wrong shapes. Bounded by
/// construction — one page, one picture, disposed here.
Future<void> warmQcfPageGlyphs(
  QcfPage page, {
  required double fontSize,
  required bool dark,
  required double pixelRatio,
  Color? ink,
  bool Function()? isCancelled,
}) async {
  if (fontSize <= 0 || pixelRatio <= 0) return;
  final cancelled = isCancelled ?? () => false;
  final style = TextStyle(
    fontFamily: QcfFontLoader.familyOf(page.page),
    fontSize: fontSize,
    height: 1,
    color: ink ?? (dark ? _inkDark : _ink),
  );
  final painters = <TextPainter>[];
  var width = 0.0;
  var height = 0.0;
  for (final line in page.lines) {
    if (!line.isText) continue;
    if (cancelled()) {
      for (final painter in painters) {
        painter.dispose();
      }
      return;
    }
    var x = 0.0;
    for (final word in line.words) {
      if (word.glyphs.isEmpty) continue;
      if (cancelled()) {
        for (final painter in painters) {
          painter.dispose();
        }
        return;
      }
      final painter = TextPainter(
        text: TextSpan(text: word.glyphs, style: style),
        textDirection: TextDirection.rtl,
        textScaler: TextScaler.noScaling,
        maxLines: 1,
      )..layout();
      painters.add(painter);
      x += painter.width + fontSize * 0.12;
    }
    width = math.max(width, x);
    height += fontSize * 1.85;
  }
  if (cancelled() || painters.isEmpty || width <= 0 || height <= 0) {
    for (final painter in painters) {
      painter.dispose();
    }
    return;
  }
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  var index = 0;
  var y = 0.0;
  for (final line in page.lines) {
    if (!line.isText) continue;
    if (cancelled()) break;
    var x = width;
    for (final word in line.words) {
      if (word.glyphs.isEmpty) continue;
      final painter = painters[index++];
      x -= painter.width + fontSize * 0.06;
      painter.paint(canvas, Offset(x, y));
      x -= fontSize * 0.06;
    }
    y += fontSize * 1.85;
  }
  final picture = recorder.endRecording();
  try {
    if (cancelled()) return;
    final image = await picture.toImage(
      (width * pixelRatio).ceil(),
      (height * pixelRatio).ceil(),
    );
    image.dispose();
  } finally {
    picture.dispose();
    for (final painter in painters) {
      painter.dispose();
    }
  }
}

/// The page's own measure: two strips and the script between them.
///
/// A page **fills the screen**. The only thing outside the script is the thin
/// strip at the top carrying the surah and the juz and the one at the bottom
/// carrying the page's number — no margin, no rule, no frame (owner,
/// 2026-12-16c: “remove the page frame borders and margins entirely”).
///
/// The script size is computed against a **full page's** line count, always, so
/// one size serves the whole mushaf: a full page fills its height exactly, and
/// a short page — the two eight-line openings — keeps that size and sits as a
/// centred block instead of eight lines stretched over the screen.
@immutable
class _PageFrame {
  const _PageFrame({
    required this.header,
    required this.footer,
    required this.line,
    required this.size,
    required this.nameStyle,
    required this.metaStyle,
    required this.safeTop,
    required this.safeBottom,
    required this.bandSide,
  });

  /// Measures the page for [constraints] under the reader's [theme].
  factory _PageFrame.of(
    BoxConstraints constraints, {
    required ReaderTheme theme,
    double safeTop = 0,
    double safeBottom = 0,
  }) {
    final w = constraints.maxWidth;
    final h = constraints.maxHeight;
    final header = math.max<double>(18, math.min<double>(30, h * 0.032));
    final footer = math.max<double>(16, math.min<double>(26, h * 0.028));
    final textH = math.max<double>(
      1,
      h - header - footer - safeTop - safeBottom,
    );
    final size = qcfScriptSize(
      Size(w, h),
      safeTop: safeTop,
      safeBottom: safeBottom,
    );
    final labelInk = theme.ink.withValues(alpha: 0.9);
    return _PageFrame(
      header: header,
      footer: footer,
      line: textH / kQcfDefaultLines,
      size: size,
      safeTop: math.max<double>(0, safeTop),
      safeBottom: math.max<double>(0, safeBottom),
      bandSide: math.max<double>(16, w * 0.05),
      nameStyle: TextStyle(
        fontFamily: kQuranicFace,
        fontSize: math.max<double>(11, header * 0.76),
        fontWeight: FontWeight.w700,
        height: 1,
        color: labelInk,
      ),
      metaStyle: TextStyle(
        fontFamily: kQuranicFace,
        fontSize: math.max<double>(10, footer * 0.8),
        fontWeight: FontWeight.w700,
        height: 1,
        color: labelInk,
      ),
    );
  }

  final double safeTop;
  final double safeBottom;
  final double bandSide;
  final double header;
  final double footer;
  final double line;
  final double size;
  final TextStyle nameStyle;
  final TextStyle metaStyle;
}

/// One page header label with its accent gradient underline.
class _PageHeaderLabel extends StatelessWidget {
  const _PageHeaderLabel({
    required this.text,
    required this.style,
    required this.accent,
  });

  final String text;
  final TextStyle style;
  final Color accent;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textScaler: TextScaler.noScaling,
        style: style,
      ),
      const SizedBox(height: 2),
      Container(
        width: 44,
        height: 1.4,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(1),
          gradient: LinearGradient(
            colors: <Color>[
              accent.withValues(alpha: 0),
              accent,
              accent.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    ],
  );
}

/// A short accent line beside the page number.
class _FooterMark extends StatelessWidget {
  const _FooterMark({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 52,
    height: 1.4,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(1),
      color: color.withValues(alpha: 0.75),
    ),
  );
}
