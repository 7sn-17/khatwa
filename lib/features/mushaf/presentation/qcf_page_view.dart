import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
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
/// * **tap on an ayah** — selects that whole ayah and raises the bar. It is the
///   primary way into selection, so it must never need a second tap.
/// * **tap on the page's margins** — clears an open selection, otherwise
///   [onSingleTap] (the reader's chrome toggle).
/// * **double tap** — the reader's fit ↔ zoomed toggle (a double tap is never
///   needed to select, so it is free to zoom again).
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
        return QcfPageBody(
          page: ready.page,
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
    super.key,
  });

  /// The page's lines, from the bundled pack.
  final QcfPage page;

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

  AyahSelection? _selection;
  bool _dragging = false;
  bool? _draggingStart;
  QcfSeed? _pendingSeed;

  /// The previous tap, and the window in which a second one is a double tap.
  ///
  /// Done here rather than with `onDoubleTap` on purpose: registering Flutter's
  /// double-tap recogniser delays **every** single tap by the double-tap
  /// timeout, and a tap that selects must answer at once. A timer closes the
  /// window, so the page keeps no notion of "now" of its own.
  Offset? _lastTapAt;
  Timer? _doubleTapTimer;

  /// How close in space two taps are one double tap, and how long they have.
  static const Duration _doubleTapWindow = Duration(milliseconds: 330);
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
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant QcfPageBody old) {
    super.didUpdateWidget(old);
    if (!identical(old.page, widget.page)) {
      _selection = null;
      _rects = <Rect>[];
      _dragging = false;
      _draggingStart = null;
      _lastTapAt = null;
      _doubleTapTimer?.cancel();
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

  /// One tap, resolved by where it landed.
  ///
  /// A tap **on an ayah selects it** — the owner asked for exactly that, and it
  /// is the page's primary action. A tap on the page's own margins clears an
  /// open selection, else toggles the reader's chrome. Two taps in quick
  /// succession are the reader's fit ↔ zoomed toggle instead (the mark the
  /// first tap made is taken back, so a zoom never leaves a stray selection).
  void _handleTapUp(TapUpDetails details) {
    final at = details.localPosition;
    final lastAt = _lastTapAt;
    final isDouble = lastAt != null && (lastAt - at).distance < _doubleTapSlop;
    _doubleTapTimer?.cancel();
    if (isDouble) {
      _lastTapAt = null;
      _clearSelection();
      widget.onToggleZoom();
      return;
    }
    _lastTapAt = at;
    _doubleTapTimer = Timer(_doubleTapWindow, () => _lastTapAt = null);
    final index = _wordAt(at);
    if (index != null) {
      final location = _ayahOf[index];
      final current = _selection;
      // Tapping the ayah that is already the selection keeps it: a tap is not
      // a toggle, and losing the mark to a second tap would be a bug.
      if (current == null || current.count != 1 || current.first != location) {
        setState(() => _selection = AyahSelection.single(location));
        widget.onSelect();
      }
      return;
    }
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
    final family = QcfFontLoader.familyOf(widget.page.page);
    final lines = widget.page.lines;
    final palette = SelectionPalette(dark: dark);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final paperColour = dark ? _paperDark : _paper;
    return ColoredBox(
      color: paperColour,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final frame = _PageFrame.of(constraints, dark: dark);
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
                  // What is shared: the frame, the paper and the printed lines.
                  // Never the selection's own bar, a sibling above it.
                  RepaintBoundary(
                    key: widget.captureKey,
                    child: ColoredBox(
                      color: paperColour,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: frame.outerHorizontal,
                          vertical: frame.outerVertical,
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: frame.rule, width: 1),
                            borderRadius: BorderRadius.circular(frame.radius),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: frame.innerHorizontal,
                              vertical: frame.innerVertical,
                            ),
                            child: Column(
                              children: <Widget>[
                                SizedBox(
                                  height: frame.strip,
                                  child: _topStrip(frame),
                                ),
                                Expanded(
                                  // One script size across the whole mushaf,
                                  // so a short page is a centred block rather
                                  // than eight lines stretched over the full
                                  // height with voids between them (which is
                                  // what pages 1 and 2 looked like).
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
                                              dark,
                                              _lineFirst[i],
                                              frame.line,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  height: frame.strip,
                                  child: _bottomStrip(frame),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  ..._bookmarkRibbons(palette),
                  ..._selectionOverlay(palette),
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

  /// The top of the page frame: the surah on the right, the juz on the left.
  Widget _topStrip(_PageFrame frame) {
    final l10n = AppLocalizations.of(context);
    final names = mushafSurahNames(l10n);
    final surahs = widget.page.surahs;
    final first = surahs.isEmpty ? 1 : surahs.first;
    final juz = mushafJuzOfPage(widget.page.page);
    final style = frame.stripStyle;
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            l10n.mushafSurahName(
              first >= 1 && first <= names.length ? names[first - 1] : '',
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: style,
          ),
        ),
        const SizedBox(width: 8),
        Text('${l10n.juz} ${arabicDigits(juz)}', maxLines: 1, style: style),
      ],
    );
  }

  /// The bottom of the page frame: the page's own number, as in print.
  Widget _bottomStrip(_PageFrame frame) => Center(
    child: Text(
      arabicDigits(widget.page.page),
      maxLines: 1,
      style: frame.stripStyle,
    ),
  );

  Widget _line(
    QcfLine line,
    String family,
    double size,
    bool dark,
    int firstWord,
    double lineHeight,
  ) {
    final ink = dark ? _inkDark : _ink;
    switch (line.type) {
      case QcfLineType.header:
        // The approved artwork, with the surah's name in its own cartouche.
        return SurahHeaderBand(surah: line.surah ?? 1, height: lineHeight);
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
    for (var i = 0; i < _keys.length; i++) {
      if (_ayahOf[i] != cursor.location) continue;
      final word = cursor.word;
      if (word != null) {
        final index = _wordIndexOf[i];
        // The medallion has no spoken index, and a split ayah's words are
        // counted from the ayah's first word, not the page's.
        if (index < 0 || index + widget.wordOffset != word) continue;
      }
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
    if (marks.isEmpty) return const SizedBox.shrink();
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(clipBehavior: Clip.none, children: marks),
      ),
    );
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

/// The printed page's own frame: its margins, its two strips and its script.
///
/// A page used to be drawn edge to edge, which read as cramped: the lines ran
/// into the screen's own edges with nothing to hold them. The frame gives the
/// page what print gives it — a margin, a strip at the top carrying the surah
/// and the juz, a strip at the bottom carrying the page number, and one
/// hairline rule around the whole of it.
///
/// The script size comes from **both** axes, and the block of lines is laid out
/// at that size rather than stretched to fill the height. A full page fills its
/// frame; a short page (the two eight-line openings) becomes a centred block
/// instead of eight lines with voids between them.
@immutable
class _PageFrame {
  const _PageFrame({
    required this.outerHorizontal,
    required this.outerVertical,
    required this.innerHorizontal,
    required this.innerVertical,
    required this.strip,
    required this.line,
    required this.size,
    required this.radius,
    required this.rule,
    required this.stripStyle,
  });

  /// Measures the frame for [constraints].
  ///
  /// The script size is computed against a **full page's** line count, always:
  /// that is what keeps one script size across the whole mushaf. A full page
  /// then fills its frame exactly; a short page keeps the same size and sits as
  /// a centred block, which is what the two openings are.
  factory _PageFrame.of(BoxConstraints constraints, {required bool dark}) {
    final w = constraints.maxWidth;
    final h = constraints.maxHeight;
    final outerHorizontal = math.max<double>(
      6,
      math.min<double>(18, w * 0.035),
    );
    final outerVertical = math.max<double>(4, math.min<double>(14, h * 0.012));
    final innerHorizontal = math.max<double>(
      4,
      math.min<double>(14, w * 0.018),
    );
    final innerVertical = math.max<double>(3, math.min<double>(10, h * 0.008));
    final contentW = w - 2 * outerHorizontal - 2 * innerHorizontal;
    final contentH = h - 2 * outerVertical - 2 * innerVertical;
    final byWidth = math.max<double>(1, contentW) / 17;
    final strip = math.max<double>(16, math.min<double>(38, byWidth * 1.5));
    final textH = math.max<double>(1, contentH - 2 * strip);
    final byHeight = textH / (kQcfDefaultLines * 1.85);
    final size = math.max<double>(1, math.min<double>(byWidth, byHeight));
    final gold = dark ? const Color(0xFFC08A2E) : const Color(0xFF8A6A2F);
    return _PageFrame(
      outerHorizontal: outerHorizontal,
      outerVertical: outerVertical,
      innerHorizontal: innerHorizontal,
      innerVertical: innerVertical,
      strip: strip,
      line: size * 1.85,
      size: size,
      radius: 10,
      // A hairline, not an ornament: it is the page's edge, the way a printed
      // page has one, and it is quiet enough to disappear behind the script.
      rule: gold.withValues(alpha: dark ? 0.30 : 0.24),
      stripStyle: TextStyle(
        fontFamily: 'IBM Plex Sans Arabic',
        fontSize: math.max(10, strip * 0.42),
        fontWeight: FontWeight.w500,
        height: 1.1,
        color: gold.withValues(alpha: dark ? 0.85 : 0.95),
      ),
    );
  }

  /// Margin between the screen's edge and the frame's rule.
  final double outerHorizontal;

  /// Margin between the screen's edge and the frame's rule.
  final double outerVertical;

  /// Margin between the frame's rule and the page's content.
  final double innerHorizontal;

  /// Margin between the frame's rule and the page's content.
  final double innerVertical;

  /// The height of the top and bottom strips (surah/juz, page number).
  final double strip;

  /// One printed line's slot, at the frame's own script size.
  final double line;

  /// The script size the page is drawn at.
  final double size;

  /// The rule's corner radius.
  final double radius;

  /// The frame's hairline.
  final Color rule;

  /// The strips' type.
  final TextStyle stripStyle;
}
