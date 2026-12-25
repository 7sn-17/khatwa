import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/core/time/damascus_time.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/mushaf/application/wird_reading.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/mushaf_run_store.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_done_card.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_share_image.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_sheets.dart';
import 'package:khatwa/features/mushaf/presentation/qcf_page_view.dart';
import 'package:khatwa/features/mushaf/presentation/recitation_card.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mazayada_provider.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/logic/providers/reading_activity_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/wird_message.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// The one Quran reader of the app.
///
/// Every place that shows a page — اقرأ الآن, the Mushaf tab, a bid's extra
/// pages, a notification that opens a page — comes through
/// `openMushafReader`, which builds this screen. There is no second reader, no
/// WebView and no image viewer for mushaf pages: one behaviour, one set of
/// gestures, one cache, one reading direction, everywhere.
///
/// The page is shown exactly as printed: the PNG already carries the surah
/// header, the frame, the basmalah and the page number, so the app adds nothing
/// on the page itself. The chrome is a temporary overlay that hides by itself.
class MushafReaderScreen extends ConsumerStatefulWidget {
  /// Creates the reader, opening on [initialPage].
  const MushafReaderScreen({
    required this.initialPage,
    this.wirdPages = const <int>[],
    this.wirdStart,
    this.onFinishWird,
    this.assignmentId,
    this.groupId,
    this.resumeFromSaved = true,
    this.highlightLocation,
    super.key,
  });

  /// The 1-based page to open on.
  final int initialPage;

  /// An ayah (`surah:ayah`) to open **selected**, e.g. from a search hit.
  ///
  /// The reader hands it to every page and only the one that prints it acts, so
  /// the member lands on the page with the ayah already marked.
  final String? highlightLocation;

  /// The wird's own first page **as the server recorded it**
  /// (`start_pointer + 1`), or null to take it from [wirdPages].
  ///
  /// The run's origin is never a local assumption: on a new device, with no
  /// hint of its own, the reader still knows exactly where the wird begins.
  final int? wirdStart;

  /// The pages of the wird this opening belongs to, in order.
  ///
  /// They are the second thing the sweep fetches (right after the page on
  /// screen), and the overlay offers «إنهاء الورد» once the last of them is
  /// reached. Empty when the reader was opened outside a wird — from the Mushaf
  /// tab, say — and then nothing is ever offered.
  final List<int> wirdPages;

  /// Whether this opening resumes the member's own position.
  ///
  /// True for every entry point that means "carry on reading" — the wird, a
  /// mazayada session, a plain open — and that is the rule: **one** position,
  /// wherever the member was last shown a page, with [initialPage] used only
  /// when there is nothing saved yet. False only for a caller that means one
  /// exact page (the Mushaf tab's surah, juz and search entries), where the
  /// member has already said which page they want.
  final bool resumeFromSaved;

  /// Ends the wird in the flow that opened the reader, once the reader closes.
  ///
  /// Deliberately a callback: finishing a wird is the wird flow's own business
  /// (it confirms a pending bid, syncs, celebrates), and merely opening pages
  /// from the Mushaf tab must never do it.
  final Future<void> Function()? onFinishWird;

  /// Today's assignment, when this opening belongs to a wird.
  ///
  /// It is what a mazayada session attaches to, and the key its state is held
  /// under — so the reader and اليوم read the same session, never two.
  final String? assignmentId;

  /// The group that assignment belongs to.
  ///
  /// The reader watches today's wird through it, which is what keeps the two
  /// screens in step: finishing from اليوم closes the completion card here, and
  /// finishing here shows up there at once.
  final String? groupId;

  @override
  ConsumerState<MushafReaderScreen> createState() => _MushafReaderScreenState();
}

class _MushafReaderScreenState extends ConsumerState<MushafReaderScreen> {
  /// How long the overlay stays after the last tap.
  static const Duration _chromeLinger = Duration(seconds: 4);

  /// How far a double tap zooms in.
  static const double _doubleTapScale = 2.4;

  final TransformationController _transform = TransformationController();
  late final PageController _pages;
  late int _page;

  /// An ayah the reader was asked to open already selected (a search hit, an
  /// ayah bookmark). A fresh object is made for every such request, so asking
  /// for the same location twice still seeds the page again.
  QcfSeed? _seed;

  /// One capture boundary per page, for «مشاركة الصفحة كصورة».
  ///
  /// It used to be a single key handed to whichever page was current, so
  /// every turn *moved* a [GlobalKey] from the outgoing page to the incoming
  /// one at the halfway point of the drag: both subtrees were reparented and
  /// both repaint boundaries invalidated mid-swipe, and the member watched
  /// the page redraw under their finger. Each page keeps its own key now;
  /// sharing reads the current page's. Keys for pages far from the one on
  /// screen are dropped by the neighbour warm-up, so the map stays the size
  /// of the pager's cache window, not of the mushaf.
  final Map<int, GlobalKey> _captureKeys = <int, GlobalKey>{};

  GlobalKey _captureKeyFor(int page) =>
      _captureKeys.putIfAbsent(page, GlobalKey.new);

  /// The pager subtree, built once and handed back identical on every
  /// rebuild that does not change what it depends on.
  ///
  /// The reader rebuilds for its chrome — a page settling, the overlay
  /// hiding, a bookmark landing — and each of those rebuilds used to rebuild
  /// every cached page with it: three pages of eighty text runs, re-created
  /// in the middle of the drag that caused the rebuild. An identical widget
  /// instance short-circuits the element update, so the pages are untouched
  /// by chrome rebuilds; theme, locale and size still reach them through
  /// their inherited-widget dependencies, and the pages still watch their
  /// own providers. The cache is keyed by everything the pager closure
  /// captures: direction, seed, wird pages and the recitation cursor.
  Widget? _pagerCache;
  ReadingDirection? _pagerDirection;
  QcfSeed? _pagerSeed;
  List<int>? _pagerWirdPages;
  ValueListenable<RecitationCursor?>? _pagerCursor;

  /// Which neighbour warm-up is current; a newer settle supersedes an older
  /// one still waiting for an idle moment.
  int _warmGeneration = 0;
  Timer? _warmTimer;

  /// What the neighbour warm-up needs to paint glyphs the way the page will:
  /// captured in [build], where inherited-widget lookups belong, because the
  /// warm-up itself runs later, at idle, outside any build.
  bool _warmDark = false;
  Size _warmSize = Size.zero;
  double _warmSafeTop = 0;
  double _warmSafeBottom = 0;
  double _warmPixelRatio = 1;

  Timer? _hideTimer;
  Timer? _pageDisplayTimer;
  int? _pageDisplayPage;
  bool _chromeVisible = true;
  bool _zoomed = false;

  /// How fast a short gesture must be to count as a flick. A quick swipe turns
  /// the page even below the distance threshold, which is what makes every
  /// direction feel responsive instead of demanding a long deliberate drag.
  static const double _flickVelocity = 260;

  /// How long a page turn takes. Short on purpose: the page should feel like it
  /// snapped to the next one, not like it scrolled there.
  static const Duration _turnDuration = Duration(milliseconds: 230);

  /// Today's wird, as it has been read: which of its pages have been on screen.
  ///
  /// Seeded from this device's own high-water mark for the run — a **hint** —
  /// and never from the account reading position, which is freely movable and
  /// so is no evidence of having read this wird (owner's report, 2026-12-15).
  /// The run's origin comes from the server.
  late WirdReading _wirdReading;

  /// The completion card has been shown (once per opening).
  bool _wirdPrompted = false;

  /// The card is scheduled for after this frame.
  bool _promptScheduled = false;

  /// A session is being opened (the wird's own finish is being written).
  bool _startingMazayada = false;

  /// A session is being recorded.
  bool _endingMazayada = false;

  /// How far the current gesture has travelled along that axis.
  ///
  /// The pager itself never receives the gesture: the zoomable page above it
  /// does, because a scale recogniser always claims a single-finger drag. So
  /// the turn is decided here, when the gesture ends, and performed as an
  /// animation - which is also why a zoomed gesture only ever pans.
  double _swipe = 0;

  ReadingDirection get _direction =>
      ref.read(readingDirectionControllerProvider);

  @override
  void initState() {
    super.initState();
    final highlight = widget.highlightLocation;
    if (highlight != null) _seed = QcfSeed(highlight);
    // The member's own position first — the page on the phone, which is what
    // «اقرأ الآن» means everywhere (wird, mazayada, plain navigation) — and the
    // caller's page only when there is nothing saved yet.
    final saved = widget.resumeFromSaved
        ? ref.read(mushafReadingPositionProvider)
        : null;
    _page = clampMushafPage(saved ?? widget.initialPage);
    // A wird session belongs to the wird: when the saved page is outside it,
    // open at its first page. The saved position is account-wide and freely
    // movable, so it can neither seed nor skip today's wird (owner's report,
    // 2026-12-15).
    if (widget.wirdPages.isNotEmpty) {
      final first = widget.wirdPages.reduce((a, b) => a < b ? a : b);
      final last = widget.wirdPages.reduce((a, b) => a > b ? a : b);
      if (_page < first || _page > last) _page = first;
    }
    // The run is seeded from **this device's** own mark for this wird, and from
    // nothing else: the account position is freely movable, so opening the
    // reader there is not evidence of having read the wird (owner's report,
    // 2026-12-15). The origin is the server's, carried in [wirdStart].
    _wirdReading = WirdReading(
      pages: widget.wirdPages,
      wirdStart: widget.wirdStart ?? _wirdFirstPage,
      resumeHint: _runHint,
    );
    // The first page is where the member starts reading: count it so the run
    // can advance page by page instead of treating the very first turn as a
    // jump. A page inside the portion that is not the first is left to the
    // resume hint; opening outside it already moved _page to the first page.
    if (widget.wirdPages.isNotEmpty && _page == _wirdFirstPage) {
      _wirdReading.saw(_page);
    }
    _pages = PageController(initialPage: _page - 1);
    _trackPageDisplay(_page);
    if (widget.resumeFromSaved && saved == null) {
      // Nothing on this device (a fresh install, cleared data): the account
      // may know the page, and it is the truth — follow it once it answers, so
      // a new phone opens where the member really stopped, not page one.
      unawaited(_followAccountPosition());
    }
    _transform.addListener(_onTransform);
    // Mushaf pages are big scans: a handful in the cache is plenty, and capping
    // it is what keeps a long reading session flat in memory.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;
    _warm(_page);
    _scheduleNeighbourWarm(_page);
    // The two images a page can carry, decoded before a page that needs one
    // is swiped to: a first decode inside the turn is one more hitch in it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final asset in const <String>[
        'assets/images/basmala.png',
        'assets/images/surah_header_light.png',
        'assets/images/surah_header_dark.png',
      ]) {
        unawaited(
          precacheImage(
            AssetImage(asset),
            context,
            onError: (error, stackTrace) {},
          ),
        );
      }
    });
    // Opening the reader is **not** a navigation: the position is saved when a
    // page is actually shown (see [_remember]), never by an open, so reopening
    // can neither move the moment nor claim a page nobody turned to.
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _pageDisplayTimer?.cancel();
    _warmTimer?.cancel();
    _transform
      ..removeListener(_onTransform)
      ..dispose();
    _pages.dispose();
    super.dispose();
  }

  /// Starts the recitation at [location], keeping the member's place after it.
  void _startRecitation(String location) {
    // The player names what it plays in the media notification, and those names
    // are the app's own strings: hand it the list the reader already holds.
    final names = mushafSurahNames(AppLocalizations.of(context));
    unawaited(
      ref
          .read(recitationControllerProvider.notifier)
          .start(
            location: location,
            nameOf: (surah) =>
                surah >= 1 && surah <= names.length ? names[surah - 1] : '',
          ),
    );
  }

  /// Follows the recitation across the page break.
  ///
  /// Only the **ayah** is watched, never the position: a page turns once every
  /// few seconds, not five times a second.
  Future<void> _followRecitation(String location) async {
    final runtime = await ref.read(qcfRuntimeProvider.future);
    final ayahs = await runtime.index.ensure();
    if (!mounted) return;
    for (final ayah in ayahs) {
      if (ayah.location != location) continue;
      if (ayah.page != _page) _goTo(ayah.page);
      return;
    }
  }

  /// Asks for everything this page needs, in priority order: the page itself,
  /// then the rest of the wird, then its immediate neighbours. File and network
  /// work only — it never rebuilds anything.
  void _warm(int page) {
    final downloader = ref.read(qcfRuntimeProvider).value?.downloader;
    if (downloader == null) return;
    downloader.request(page);
    if (widget.wirdPages.isNotEmpty) {
      downloader.hint(widget.wirdPages, priority: QcfDownloader.priorityWird);
    }
    downloader.hint(<int>[
      page - 1,
      page + 1,
      page - 2,
      page + 2,
    ], priority: QcfDownloader.priorityNeighbour);
  }

  Future<void> _remember(int page) =>
      ref.read(mushafReadingPositionProvider.notifier).setPage(page);

  /// Follows the account's position when this device had none of its own: a
  /// phone that has just been installed opens on the page the member really
  /// stopped on, not on the default it was handed.
  Future<void> _followAccountPosition() async {
    final page = await ref
        .read(mushafReadingPositionProvider.notifier)
        .reconciled();
    if (!mounted || page == null || page == _page) return;
    // A wird session is not moved onto a page outside the wird: the account's
    // position may be anywhere, and following it would undo the reason the
    // session opens at the wird's first page.
    if (widget.wirdPages.isNotEmpty && !widget.wirdPages.contains(page)) {
      return;
    }
    _goTo(page);
  }

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _onPageChanged(int index) {
    final page = clampMushafPage(index + 1);
    setState(() => _page = page);
    _warm(page);
    // The reading position and the wird's progress are committed when the pages
    // settle (see [_commitPage]): this fires at the halfway point of a drag,
    // and a page the member pulled back is a page nobody read.
    _scheduleHide();
    // A turn always starts from the whole page. Only when it was actually
    // zoomed: assigning a fresh identity matrix notifies every page's viewer
    // even when nothing moved, in the middle of the drag.
    if (!_transform.value.isIdentity()) {
      _transform.value = Matrix4.identity();
    }
  }

  void _goTo(int page) {
    final target = clampMushafPage(page);
    if (target == _page) return;
    if ((target - _page).abs() == 1) {
      // One page: the printed page slides in, exactly like a swipe. A long jump
      // is instant on purpose — animating hundreds of pages would build every
      // one of them and turn 60 fps into a slideshow.
      _pages.animateToPage(
        target - 1,
        duration: _turnDuration,
        curve: Curves.easeOutCubic,
      );
    } else {
      _pages.jumpToPage(target - 1);
    }
    setState(() => _page = target);
    _warm(target);
    // A jump is deliberate, so it is recorded at once rather than waited for.
    _commitPage(target);
    _scheduleHide();
  }

  /// The index and the pager offset the finger's drag began at.
  int _dragFromPage = 0;
  double _dragFrom = 0;

  /// The page whose settling has already been recorded, so the account's
  /// position and the wird's progress are each committed once per page.
  int? _committedPage;

  /// How far a drag must travel to turn the page on its own, as a fraction of
  /// the page. Under it the page comes back — unless the gesture was thrown.
  static const double _turnFraction = 0.35;

  /// What a throw is worth in that decision, as a fraction of a page.
  ///
  /// A quick flick therefore turns even from a few pixels, and a throw *back*
  /// can pull a drag that had already gone past the halfway point home again —
  /// so the page lands where the hand left it, not where it happened to drift.
  static const double _flickWeight = 0.6;

  void _onGestureStart(ScaleStartDetails details) {
    _swipe = 0;
    _dragFromPage = (_pages.page ?? (_page - 1).toDouble()).round();
    _dragFrom = _pages.hasClients ? _pages.position.pixels : 0;
  }

  /// The page follows the hand.
  ///
  /// The pager's own offset moves with the finger, 1:1, in all three reading
  /// directions — instead of the drag being measured and released as a jump
  /// (owner, 2026-12-17: «متناسق مع حركة اليد»). The pager is the thing that
  /// moves, so the page under the finger is the page that arrives, and nothing
  /// is rebuilt per frame to do it.
  void _onGestureUpdate(ScaleUpdateDetails details) {
    _swipe += _direction.isVertical
        ? details.focalPointDelta.dy
        : details.focalPointDelta.dx;
    if (_zoomed || !_pages.hasClients) return;
    final position = _pages.position;
    final target = (_dragFrom + _travel).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target != position.pixels) position.jumpTo(target);
  }

  /// How far the gesture has travelled **towards the next page**.
  ///
  /// Positive means onwards, whichever direction the mushaf is read in, so the
  /// rest of the code reasons about one sign (see [ReadingDirection]); the
  /// axis, the sign and the pager's own `reverse` never disagree because this
  /// is the same expression the threshold used to be judged by.
  double get _travel => _direction.reversed ? _swipe : -_swipe;

  /// Where the hand left the page, and how fast it was thrown.
  ///
  /// A drag that has travelled [_turnFraction] of the page turns; a throw turns
  /// even a short one; a throw back can undo a long one. The settle itself is
  /// quick and proportional to the distance left, so a page that is almost
  /// there lands almost at once and a long throw does not float.
  Future<void> _onGestureEnd(ScaleEndDetails details) async {
    final travel = _travel;
    _swipe = 0;
    if (_zoomed || !_pages.hasClients) return;
    final position = _pages.position;
    final viewport = position.viewportDimension;
    if (viewport <= 0) return;
    final flick = _direction.isVertical
        ? details.velocity.pixelsPerSecond.dy
        : details.velocity.pixelsPerSecond.dx;
    final flung = _direction.reversed ? flick : -flick;
    final page = _pages.page;
    if (page == null) return;

    final thrown = flung.abs() >= _flickVelocity ? (flung > 0 ? 1.0 : -1.0) : 0;
    final settle = travel / viewport + thrown * _flickWeight;
    final step = settle >= _turnFraction
        ? 1
        : (settle <= -_turnFraction ? -1 : 0);
    final target = (_dragFromPage + step).clamp(0, kMushafPageCount - 1);

    final remaining = (target - page).abs().clamp(0.0, 1.0);
    await _pages.animateToPage(
      target,
      duration: Duration(milliseconds: (140 + 180 * remaining).round()),
      curve: Curves.easeOutCubic,
    );
    if (!mounted) return;
    // The page is recorded when it has **settled**: onPageChanged fires at the
    // halfway point of a drag, so recording there would count a page the member
    // pulled back.
    _commitPage(clampMushafPage(target + 1));
  }

  /// Records the page the member has settled on: the account's reading
  /// position, and this session's own progress through the wird.
  /// Starts the 30-second display timer for [page]. The server counts a page
  /// only after this much continuous display; a turn cancels the timer.
  void _trackPageDisplay(int page) {
    _pageDisplayTimer?.cancel();
    _pageDisplayPage = page;
    final shown = DateTime.now();
    _pageDisplayTimer = Timer(const Duration(seconds: 30), () {
      if (!mounted || _pageDisplayPage != page || _page != page) return;
      unawaited(
        ref
            .read(readingActivitySyncProvider)
            .recordPage(
              PageReadEvent(
                page: page,
                shownAt: shown,
                completedAt: DateTime.now(),
                groupId: widget.groupId,
              ),
            ),
      );
    });
  }

  void _commitPage(int page) {
    if (page == _committedPage) return;
    _committedPage = page;
    _trackPageDisplay(page);
    unawaited(_remember(page));
    _noteReading(page);
    // The member has settled and is reading: this is the idle moment the
    // next page's glyphs are rasterised in, so the swipe that follows does
    // not pay for them.
    _scheduleNeighbourWarm(page);
  }

  /// Warms the pages around [page] while the member reads it.
  ///
  /// The pager already builds and lays out two pages either side, and their
  /// fonts load with them — but a viewport paints only what is visible, so
  /// a neighbour's glyphs were rasterised for the first time inside the
  /// first swipe to it. Here, a beat after a settle — the turn finished,
  /// the member reading — the two immediate neighbours have their pack
  /// entry read, their font ensured and their glyphs rasterised into a
  /// throw-away picture (see `warmQcfPageGlyphs`); the pages two away get
  /// pack and font only, which is all their own build will ask for.
  /// Nothing here rebuilds anything, and a newer settle supersedes a
  /// warm-up still waiting: turning pages quickly never queues a backlog of
  /// stale work behind the finger.
  void _scheduleNeighbourWarm(int page) {
    final generation = ++_warmGeneration;
    _warmTimer?.cancel();
    _warmTimer = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_warmNeighbours(page, generation)),
    );
  }

  Future<void> _warmNeighbours(int page, int generation) async {
    try {
      if (!mounted || generation != _warmGeneration) return;
      final dark = _warmDark;
      final pixelRatio = _warmPixelRatio;
      final fontSize = _warmSize.isEmpty
          ? 0.0
          : qcfScriptSize(
              _warmSize,
              safeTop: _warmSafeTop,
              safeBottom: _warmSafeBottom,
            );
      // Never force the runtime into being, and never fetch a font
      // from here: warming is for what is already on the phone. A
      // neighbour whose font is still downloading is the sweep's
      // business (see [_warm]); its own page load fetches it when it
      // is reached, exactly as before.
      final runtime = ref.read(qcfRuntimeProvider).value;
      if (runtime == null) return;
      bool stale() =>
          !mounted || generation != _warmGeneration || _page != page;
      for (final neighbour in <int>[page + 1, page - 1]) {
        if (stale()) return;
        if (neighbour < 1 || neighbour > kMushafPageCount) continue;
        if (!runtime.store.hasPage(neighbour)) continue;
        final data = await runtime.data.page(neighbour);
        if (!await runtime.fonts.ensure(neighbour)) continue;
        if (stale()) return;
        await warmQcfPageGlyphs(
          data,
          fontSize: fontSize,
          dark: dark,
          pixelRatio: pixelRatio,
        );
      }
      for (final neighbour in <int>[page + 2, page - 2]) {
        if (stale()) return;
        if (neighbour < 1 || neighbour > kMushafPageCount) continue;
        if (!runtime.store.hasPage(neighbour)) continue;
        await runtime.data.page(neighbour);
        await runtime.fonts.ensure(neighbour);
      }
      // Capture keys live only for the cache window around the page
      // on screen (see [_captureKeys]).
      _captureKeys.removeWhere((keyPage, _) => (keyPage - page).abs() > 3);
    } on Object {
      // Warming is best-effort: a page that could not be warmed loads
      // the ordinary way when it is reached, exactly as before.
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_chromeLinger, () {
      if (mounted) setState(() => _chromeVisible = false);
    });
  }

  /// Holds the chrome up while the scrubber is being used.
  ///
  /// The auto-hide timer used to run on regardless, so a finger that was still
  /// dragging the page slider could lose the bar mid-gesture after four
  /// seconds — the exact moment a long, precise seek needs it. Touching the
  /// slider cancels the timer, and only lifting the finger restarts it.
  void _holdChrome() => _hideTimer?.cancel();

  void _toggleChrome() {
    setState(() => _chromeVisible = !_chromeVisible);
    if (_chromeVisible) _scheduleHide();
  }

  /// An ayah was tapped: the chrome steps aside for the selection's own bar.
  ///
  /// Only ever hides — a tap that marks an ayah must not also toggle the
  /// chrome back on, or the bar would land under the top bar.
  void _onSelect() {
    _hideTimer?.cancel();
    if (_chromeVisible) setState(() => _chromeVisible = false);
  }

  void _toggleZoom() {
    setState(() {
      if (_zoomed) {
        _transform.value = Matrix4.identity();
        _zoomed = false;
      } else {
        _transform.value = Matrix4.diagonal3Values(
          _doubleTapScale,
          _doubleTapScale,
          1,
        );
        _zoomed = true;
      }
    });
  }

  /// Saves or clears the current page as a bookmark.
  ///
  /// The bookmarks are this device's own (shared preferences, beside the
  /// reading position), the icon in the bar *is* the state, and one quiet toast
  /// confirms the write — nothing is claimed before it is stored.
  void _toggleBookmark() {
    final saved = ref.read(mushafBookmarksProvider).contains(_page);
    unawaited(ref.read(mushafBookmarksProvider.notifier).toggle(_page));
    final l10n = AppLocalizations.of(context);
    KhatwaToast.show(
      context,
      title: saved ? l10n.bookmarkRemoved : l10n.bookmarkSaved,
      icon: saved ? Lu.bookmark : Lu.bookMarked,
    );
  }

  /// Opens the saved bookmarks **over** the page, never as a second screen.
  void _openBookmarks() {
    // The ayah list needs the index to know which page a saved ayah lives on;
    // asking for it now means the tap that follows is instant.
    unawaited(ref.read(qcfSearchWarmupProvider.future));
    unawaited(
      showMushafBookmarksSheet(
        context,
        onOpenPage: _goTo,
        onOpenAyah: _openBookmarkAyah,
      ),
    );
  }

  /// Jumps to a bookmarked ayah and marks it, so the member sees where they
  /// landed (the same selection the reader's own double tap makes).
  Future<void> _openBookmarkAyah(String location) async {
    final runtime = await ref.read(qcfRuntimeProvider.future);
    final ayahs = await runtime.index.ensure();
    if (!mounted) return;
    for (final ayah in ayahs) {
      if (ayah.location != location) continue;
      setState(() => _seed = QcfSeed(location));
      _goTo(ayah.page);
      return;
    }
  }

  /// Picks one direction outright (the quick-settings sheet).
  Future<void> _setDirection(ReadingDirection direction) async {
    await ref.read(readingDirectionControllerProvider.notifier).set(direction);
  }

  /// Shares the page **as the reader lays it out**: the surah band, the basmala
  /// and every line in the QCF script, at print resolution, with no chrome and
  /// no selection.
  ///
  /// It is captured from the page's own boundary, which the reader hands to the
  /// page on screen — so the shared image is what the member is looking at, and
  /// never a screenshot of the whole screen.
  Future<void> _sharePage() async {
    final l10n = AppLocalizations.of(context);
    KhatwaToast.show(context, title: l10n.readerSharePreparing);
    final file = await renderPageForSharing(_captureKeyFor(_page), page: _page);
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
          subject: l10n.readerPageOf(l10n.page, _page, kMushafPageCount),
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

  /// Jump to a page (the same sheet the tab uses).
  Future<void> _openGoTo() =>
      showMushafGoToPageSheet(context, currentPage: _page, onGoTo: _goTo);

  /// The ⋮ menu: the three things a reader reaches for without leaving the
  /// page — a jump, the theme, and the reading settings.
  ///
  /// Sharing has its own button in the bar (a page is often shared), and the
  /// direction moved to the settings sheet, so neither is repeated here.
  Future<void> _openMenu() => showKhatwaModalBottomSheet<void>(
    context: context,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext);
      final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
      return _ReaderMenuSheet(
        rows: <_ReaderMenuRow>[
          _ReaderMenuRow(
            icon: Lu.bookOpen,
            label: l10n.goToPage,
            onTap: () {
              Navigator.of(sheetContext).pop();
              unawaited(_openGoTo());
            },
          ),
          _ReaderMenuRow(
            icon: isDark ? Lu.sun : Lu.moon,
            label: isDark ? l10n.dayMode : l10n.nightMode,
            onTap: () {
              Navigator.of(sheetContext).pop();
              // The same notifier the Profile switch moves: it is what the
              // app's theme is built from (and what persists the choice), so
              // the reader really does flip with the page on screen. The
              // app's own cross-fade handles the swap, so the printed page
              // never flashes.
              khatwaThemeNotifier.toggle();
            },
          ),
          _ReaderMenuRow(
            icon: Lu.slidersHorizontal,
            label: l10n.readerQuickSettings,
            onTap: () {
              Navigator.of(sheetContext).pop();
              unawaited(_openQuickSettings());
            },
          ),
        ],
      );
    },
  );

  /// The bottom bar's own button: **only** how the page turns. Everything else
  /// that used to live here has a better home (the ⋮ menu), and a settings
  /// sheet with three choices is one glance instead of a list.
  Future<void> _openQuickSettings() => showKhatwaModalBottomSheet<void>(
    context: context,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _ReaderSettingsSheet(
      direction: ref.read(readingDirectionControllerProvider),
      onDirection: (direction) => unawaited(_setDirection(direction)),
    ),
  );

  Future<void> _finishWird() async {
    final finish = widget.onFinishWird;
    if (finish == null) return;
    Navigator.of(context).pop();
    // The wird is done: nothing should seed it again today.
    final groupId = widget.groupId;
    if (groupId != null) {
      unawaited(_runStore.forget(groupId: groupId, day: _runDay));
    }
    await finish();
  }

  /// The wird's own last page (0 when this opening is not a wird).
  int get _wirdEndPage => widget.wirdPages.isEmpty
      ? 0
      : widget.wirdPages.reduce((a, b) => a > b ? a : b);

  /// The wird's own first page (0 when this opening is not a wird).
  int get _wirdFirstPage => widget.wirdPages.isEmpty
      ? 0
      : widget.wirdPages.reduce((a, b) => a < b ? a : b);

  /// Today's Damascus day, the run mark's key — so yesterday's mark can never
  /// seed today's wird.
  String get _runDay => DamascusTime.dayKey(DateTime.now());

  MushafRunStore get _runStore =>
      MushafRunStore(ref.read(sharedPreferencesProvider));

  /// This device's own mark for today's run, or null when it has none — a new
  /// device, or one that has not read this wird yet.
  int? get _runHint {
    final groupId = widget.groupId;
    if (groupId == null || widget.wirdPages.isEmpty) return null;
    return _runStore.read(groupId: groupId, day: _runDay);
  }

  /// A page was put on screen: it counts towards the wird's completion, and —
  /// beyond the wird — towards an open mazayada session.
  ///
  /// Both are *positions*, never page turns: a set of the pages really shown
  /// cannot count one twice, whichever way the member reads.
  void _noteReading(int page) {
    if (widget.wirdPages.isNotEmpty) {
      final before = _wirdReading.reachedPage;
      _wirdReading.saw(page);
      final after = _wirdReading.reachedPage;
      if (after != null && after != before) {
        // A page really read: this is the mark a later opening on **this**
        // device may resume from — and the only thing it may resume from.
        final groupId = widget.groupId;
        if (groupId != null) {
          unawaited(
            _runStore.write(groupId: groupId, day: _runDay, page: after),
          );
        }
      }
      _maybePromptCompletion();
    }
    final assignmentId = widget.assignmentId;
    if (assignmentId != null && page > _wirdEndPage) {
      unawaited(
        ref
            .read(mazayadaSessionControllerProvider(assignmentId).notifier)
            .sawPage(page),
      );
    }
  }

  /// Today's wird is finished the moment the member turns the page **past** its
  /// last page and the wird is still open (owner, 2026-12-13).
  ///
  /// Landing on the last page is not finishing it: they are still reading that
  /// page, and the card over it would rush them. So the gate is
  /// `WirdReading.completionDue` — `saw(lastPage + 1)` — and sitting on the
  /// last page leaves the ordinary «أنهيت وردي» button as the way to finish.
  /// Reaching a page beyond the portion raises this card even when the run was
  /// not read in full; the card's copy says which case it is, and skipped pages
  /// are still never counted as read.
  void _maybePromptCompletion() {
    if (_wirdPrompted) return;
    final assignmentId = widget.assignmentId;
    final groupId = widget.groupId;
    if (assignmentId == null || groupId == null) return;
    if (widget.wirdPages.isEmpty) return;
    if (!_wirdReading.completionDue) return;
    final view = ref.read(todayWirdProvider(groupId)).value;
    if (view == null || view.isCompleted) return;
    _wirdPrompted = true;
    // Raised after the frame it was decided in — never from inside a scroll
    // callback's own frame.
    final completed = _wirdReading.isComplete;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_celebrateCompletion(completed: completed));
    });
  }

  Future<void> _celebrateCompletion({required bool completed}) async {
    final choice = await showMushafWirdDoneDialog(
      context,
      pages: widget.wirdPages.length,
      completed: completed,
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case WirdDoneChoice.finish:
        await _finishWird();
      case WirdDoneChoice.mazayada:
        await _startMazayada();
    }
  }

  /// «مزايدة»: the day's wird is finished first — the very write «إنهاء الورد»
  /// makes, through the same provider اليوم reads, so the two screens can never
  /// disagree about it — and then a session opens and the member reads on.
  Future<void> _startMazayada() async {
    final groupId = widget.groupId;
    final assignmentId = widget.assignmentId;
    if (groupId == null || assignmentId == null) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _startingMazayada = true);
    try {
      await ref.read(todayWirdProvider(groupId).notifier).complete();
    } on WirdException catch (error) {
      if (!mounted) return;
      setState(() => _startingMazayada = false);
      KhatwaToast.show(
        context,
        title: wirdErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return;
    } on Object {
      // The provider queues an offline finish, so this is only reached when the
      // write really failed: say so instead of claiming a session.
      if (!mounted) return;
      setState(() => _startingMazayada = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return;
    }
    if (!mounted) return;
    // The session starts where the member is *reading now* — the page actually
    // on screen — and never behind the wird it follows. Seeding it with
    // `_wirdEndPage + 1` counted a page that had never been displayed (the
    // phantom first page the anti-cheat audit found).
    final fromPage = _page > _wirdEndPage ? _page : _wirdEndPage + 1;
    await ref
        .read(mazayadaSessionControllerProvider(assignmentId).notifier)
        .start(groupId: groupId, fromPage: fromPage);
    if (!mounted) return;
    setState(() => _startingMazayada = false);
    KhatwaToast.show(
      context,
      title: l10n.mazayadaStarted,
      icon: LucideIcons.gavel,
    );
  }

  /// «إنهاء مزايدة»: the session is recorded (or kept for a connection) and the
  /// member goes back to where they came from. Nothing else is asked of them.
  Future<void> _endMazayada() async {
    final assignmentId = widget.assignmentId;
    if (assignmentId == null || _endingMazayada) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _endingMazayada = true);
    final result = await ref
        .read(mazayadaSessionControllerProvider(assignmentId).notifier)
        .end();
    if (!mounted) return;
    setState(() => _endingMazayada = false);
    switch (result.status) {
      case MazayadaEnd.saved:
        KhatwaToast.show(
          context,
          title: l10n.mazayadaSaved(result.pages),
          icon: LucideIcons.gavel,
        );
        Navigator.of(context).maybePop();
      case MazayadaEnd.queued:
        KhatwaToast.show(context, title: l10n.mazayadaPendingSync);
        Navigator.of(context).maybePop();
      case MazayadaEnd.nothingNew:
        KhatwaToast.show(context, title: l10n.mazayadaNothingNew);
      case MazayadaEnd.refused:
        KhatwaToast.show(
          context,
          title: l10n.mazayadaFailed,
          type: ToastType.error,
        );
      case MazayadaEnd.none:
        break;
    }
  }

  /// The selection bar's «استماع»: hear the selected ayahs from the first.
  void _onListenLocations(List<String> locations) {
    if (locations.isNotEmpty) _startRecitation(locations.first);
  }

  /// The pager, cached identical across chrome rebuilds (see [_pagerCache]).
  Widget _pager(ReadingDirection direction) {
    final cursor = ref.read(recitationControllerProvider.notifier).cursor;
    final cached = _pagerCache;
    if (cached != null &&
        _pagerDirection == direction &&
        identical(_pagerSeed, _seed) &&
        identical(_pagerWirdPages, widget.wirdPages) &&
        identical(_pagerCursor, cursor)) {
      return cached;
    }
    _pagerDirection = direction;
    _pagerSeed = _seed;
    _pagerWirdPages = widget.wirdPages;
    _pagerCursor = cursor;
    return _pagerCache = Directionality(
      textDirection: TextDirection.ltr,
      child: PageView.builder(
        controller: _pages,
        scrollDirection: direction.isVertical ? Axis.vertical : Axis.horizontal,
        reverse: direction.reversed,
        // The zoomable page owns every gesture; the pager only ever
        // moves when this screen asks it to (see _onGestureEnd).
        physics: const NeverScrollableScrollPhysics(),
        // Build, lay out and load the fonts of two pages either side,
        // while the member is still reading the page on screen. One page
        // either side was not enough: the moment a drag moved, the cache
        // window shifted and the page two away was created *during* the
        // turn — its pack read, its font inflated and registered, its
        // eighty text runs built, all competing with the finger. Two
        // pages of cache moves that work to the settle before it, and
        // the window is still bounded: five page trees, never the mushaf.
        allowImplicitScrolling: true,
        scrollCacheExtent: const ScrollCacheExtent.viewport(2),
        itemCount: kMushafPageCount,
        onPageChanged: _onPageChanged,
        itemBuilder: (context, index) => _MushafPageText(
          // A page's identity is its number, so its element — selection,
          // measured rectangles, loaded font — follows it through the
          // cache window instead of being recycled for another page.
          key: ValueKey<int>(index + 1),
          page: index + 1,
          wirdPages: widget.wirdPages,
          transform: _transform,
          onSingleTap: _toggleChrome,
          onToggleZoom: _toggleZoom,
          onSelect: _onSelect,
          onListen: _onListenLocations,
          cursor: cursor,
          seed: _seed,
          captureKey: _captureKeyFor(index + 1),
          onGestureStart: _onGestureStart,
          onGestureUpdate: _onGestureUpdate,
          onGestureEnd: _onGestureEnd,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    // Captured for the idle neighbour warm-up (see [_warmDark]).
    _warmDark = Theme.of(context).brightness == Brightness.dark;
    _warmSize = MediaQuery.sizeOf(context);
    _warmSafeTop = MediaQuery.viewPaddingOf(context).top;
    _warmSafeBottom = MediaQuery.viewPaddingOf(context).bottom;
    _warmPixelRatio = MediaQuery.devicePixelRatioOf(context);
    // The page-turn direction: the pager below takes its axis from it, and
    // watching it here is what makes a change in the settings sheet rebuild.
    final direction = ref.watch(readingDirectionControllerProvider);
    final lastWirdPage = _wirdEndPage;
    final assignmentId = widget.assignmentId;
    final groupId = widget.groupId;
    // The wird's own state, from the same provider اليوم reads: finished on
    // either screen, this reader knows at once.
    final wirdCompleted =
        groupId != null &&
        (ref.watch(todayWirdProvider(groupId)).value?.isCompleted ?? false);
    // The open session (this reader's own, or one started from اليوم): the page
    // is inset by its bar, so the bar can never cover the text.
    final session = assignmentId == null
        ? null
        : ref.watch(mazayadaSessionControllerProvider(assignmentId));
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final mazayadaHeight = session != null || _startingMazayada
        ? _MazayadaBar.height + bottomInset
        : 0.0;
    // The recitation is a state, not a menu. Its card floats over the page and
    // takes no space from it — the member puts it where they want it — so the
    // page keeps the whole screen even while a recitation is open.
    final reciting = ref.watch(
      recitationControllerProvider.select((state) => state.active),
    );
    final barHeight = mazayadaHeight;
    // The warm-up scheduled at open may have found no runtime yet; when it
    // lands, warm the opening page's neighbours then.
    ref.listen(qcfRuntimeProvider, (previous, next) {
      if (next.hasValue && !(previous?.hasValue ?? false)) {
        _scheduleNeighbourWarm(_page);
      }
    });
    // The recitation crosses the page break by itself; the reader follows it.
    ref.listen(recitationControllerProvider.select((state) => state.location), (
      previous,
      next,
    ) {
      if (next != null && next != previous) {
        unawaited(_followRecitation(next));
      }
    });
    // A session that ended without a connection lands as soon as there is one.
    if (assignmentId != null) ref.watch(pendingMazayadaProvider);
    // The completion card is raised after the frame it was decided in, never
    // during a build, and only when the member has turned past the wird (see
    // `WirdReading.completionDue`).
    if (assignmentId != null &&
        groupId != null &&
        !_wirdPrompted &&
        !_promptScheduled &&
        !wirdCompleted &&
        widget.wirdPages.isNotEmpty &&
        _wirdReading.completionDue) {
      _promptScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _promptScheduled = false;
        if (mounted) _maybePromptCompletion();
      });
    }
    return KhatwaBackScope(
      child: Scaffold(
        // The letterbox around a page matches the app's own mode, so a dark
        // reading never shows a bright frame and vice versa.
        backgroundColor: tokens.bg,
        body: Stack(
          children: <Widget>[
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              bottom: barHeight,
              // The page itself interprets its own taps now: a selection it
              // owns, and the chrome toggle it hands back up (see QcfPageView).
              child: _pager(direction),
            ),
            if (_chromeVisible) ...<Widget>[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _ReaderTopBar(
                  page: _page,
                  bookmarked: ref
                      .watch(mushafBookmarksProvider)
                      .contains(_page),
                  onToggleBookmark: _toggleBookmark,
                  onShowBookmarks: _openBookmarks,
                  onShare: () => unawaited(_sharePage()),
                  onOpenMenu: () => unawaited(_openMenu()),
                  onClose: () => Navigator.of(context).maybePop(),
                ),
              ),
              Positioned(
                bottom: barHeight,
                left: 0,
                right: 0,
                child: _ReaderBottomBar(
                  page: _page,
                  onSeek: _goTo,
                  onSeekStart: _holdChrome,
                  onSeekEnd: _scheduleHide,
                  onQuickSettings: () => unawaited(_openQuickSettings()),
                  // The bar's own «إنهاء الورد» stays as the way out for a
                  // reading the card did not cover (a member who skipped pages
                  // inside the wird). Once the wird is finished, or a
                  // session is open, there is nothing for it to do.
                  onFinish:
                      _page >= lastWirdPage &&
                          !wirdCompleted &&
                          session == null &&
                          widget.onFinishWird != null
                      ? () => unawaited(_finishWird())
                      : null,
                ),
              ),
            ],
            if (mazayadaHeight > 0)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: _MazayadaBar(
                  pages: session?.count ?? 0,
                  starting: _startingMazayada,
                  busy: _endingMazayada,
                  onEnd: () => unawaited(_endMazayada()),
                ),
              ),
            if (reciting)
              // The card floats above the page, above the chrome and above
              // the mazayada strip: a recitation is a state, so nothing may
              // hide it, its own place is the member's to choose, and a
              // freshly placed one keeps clear of the strip below.
              Positioned.fill(
                child: RecitationCard(
                  bottomInset: bottomInset + _ReaderBottomBar.height,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One page of the mushaf: the printed page drawn from the QCF pack, fit to the
/// screen and zoomable.
class _MushafPageText extends ConsumerWidget {
  const _MushafPageText({
    required this.page,
    required this.wirdPages,
    required this.transform,
    required this.onSingleTap,
    required this.onToggleZoom,
    required this.onSelect,
    required this.onListen,
    required this.onGestureStart,
    required this.onGestureUpdate,
    required this.onGestureEnd,
    this.cursor,
    this.seed,
    this.captureKey,
    super.key,
  });

  final int page;
  final List<int> wirdPages;
  final TransformationController transform;
  final VoidCallback onSingleTap;
  final VoidCallback onToggleZoom;
  final VoidCallback onSelect;
  final ValueChanged<List<String>> onListen;
  final ValueListenable<RecitationCursor?>? cursor;
  final GestureScaleStartCallback onGestureStart;
  final GestureScaleUpdateCallback onGestureUpdate;
  final GestureScaleEndCallback onGestureEnd;
  final QcfSeed? seed;
  final GlobalKey? captureKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RepaintBoundary(
      child: InteractiveViewer(
        transformationController: transform,
        minScale: 1,
        maxScale: 4,
        // Panning only has an effect once zoomed: at fit scale the page
        // already fits, so the clamp leaves it exactly where it is - while
        // the interaction still reports its travel to the screen above.
        onInteractionStart: onGestureStart,
        onInteractionUpdate: onGestureUpdate,
        onInteractionEnd: onGestureEnd,
        child: QcfPageView(
          page: page,
          wirdPages: wirdPages,
          transform: transform,
          onSingleTap: onSingleTap,
          onToggleZoom: onToggleZoom,
          onSelect: onSelect,
          onListen: onListen,
          cursor: cursor,
          seed: seed,
          captureKey: captureKey,
        ),
      ),
    );
  }
}

/// The mazayada bar: while a session is open, this is where the member ends it.
///
/// Deliberately **not** part of the chrome that hides after four seconds: the
/// owner's rule is that «إنهاء مزايدة» stays visible for the whole session. It
/// takes a strip of its own at the bottom, and the pager is inset by it, so
/// the page above is never covered — the Quran stays the thing on screen.
class _MazayadaBar extends StatelessWidget {
  const _MazayadaBar({
    required this.pages,
    required this.starting,
    required this.busy,
    required this.onEnd,
  });

  /// The bar's content height. The reader adds the system's bottom inset, and
  /// insets the pager by the same total, so the two can never disagree.
  static const double height = 66;

  /// The pages read in the session so far.
  final int pages;

  /// The session is being opened (the wird's own finish is being written).
  final bool starting;

  /// The session is being recorded.
  final bool busy;

  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final waiting = starting || busy;
    return _ChromeSurface(
      border: Border(top: BorderSide(color: tokens.line)),
      child: SafeArea(
        top: false,
        // Exactly the height the pager is inset by, so the two can never
        // leave a strip of background between the page and the bar.
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: <Widget>[
                const Icon(
                  LucideIcons.gavel,
                  size: 18,
                  color: KhatwaColors.gold,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        l10n.mazayadaActive,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.rowTitle(tokens.ink)
                            .copyWith(fontSize: 13.5),
                      ),
                      Text(
                        starting
                            ? l10n.mazayadaStarting
                            : l10n.mazayadaMore(pages),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KhatwaText.body(tokens.muted)
                            .copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 150,
                  child: KhatwaGoldButton(
                    label: l10n.mazayadaEnd,
                    busy: waiting,
                    busyLabel: l10n.mazayadaEnding,
                    height: 44,
                    onPressed: onEnd,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The temporary top bar: where you are, and the actions that belong to a page.
///
/// Deliberately thin — one line of type, the actions on the **left** (the end
/// of the row in Arabic, where a thumb reaches), and a 2px line of progress
/// along the bottom edge instead of a bulky slider. The scrubbing itself lives
/// in the bottom bar, where a finger can reach it without covering the page.
class _ReaderTopBar extends StatelessWidget {
  const _ReaderTopBar({
    required this.page,
    required this.bookmarked,
    required this.onToggleBookmark,
    required this.onShowBookmarks,
    required this.onShare,
    required this.onOpenMenu,
    required this.onClose,
  });

  final int page;

  /// Whether this page is already saved — the action's own settled state.
  final bool bookmarked;

  final VoidCallback onToggleBookmark;

  /// A long press on the bookmark opens the saved list; a tap only saves.
  final VoidCallback onShowBookmarks;

  /// Shares the printed page itself (the stored PNG, untouched).
  final VoidCallback onShare;

  final VoidCallback onOpenMenu;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final name = mushafSurahNames(l10n)[mushafSurahOfPage(page) - 1];
    return _ChromeSurface(
      border: Border(bottom: BorderSide(color: tokens.line)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 2),
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: onClose,
                    iconSize: 21,
                    color: tokens.ink,
                    tooltip: l10n.commonClose,
                    icon: const Icon(LucideIcons.x),
                  ),
                  Expanded(
                    child: Text(
                      // One line, exactly what the page is: «البقرة · صفحة 3 من
                      // 604». The page image itself carries the rest.
                      '${l10n.mushafSurahName(name)} · '
                      '${l10n.readerPageOf(l10n.page, page, kMushafPageCount)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KhatwaText.rowSub(tokens.ink),
                    ),
                  ),
                  const SizedBox(width: 4),
                  // The three controls, on the inline-end side (the physical
                  // LEFT in the Arabic layout): save this page, share the page
                  // itself, and reach the rest without leaving the mushaf. How
                  // the page turns lives in the settings sheet — one place per
                  // decision, never two buttons for the same one.
                  _ChromeIconButton(
                    icon: bookmarked ? Lu.bookMarked : Lu.bookmark,
                    color: bookmarked ? KhatwaColors.gold : tokens.ink,
                    tooltip: bookmarked
                        ? l10n.bookmarkRemove
                        : l10n.bookmarkAdd,
                    onPressed: onToggleBookmark,
                    onLongPress: onShowBookmarks,
                  ),
                  _ChromeIconButton(
                    icon: Lu.share2,
                    color: tokens.ink,
                    tooltip: l10n.readerSharePage,
                    onPressed: onShare,
                  ),
                  _ChromeIconButton(
                    icon: LucideIcons.moreVertical,
                    color: tokens.ink,
                    tooltip: l10n.readerMore,
                    onPressed: onOpenMenu,
                  ),
                ],
              ),
            ),
          ),
          // Where the reader is in the current juz, at a glance — never a
          // control. Measuring the whole 604-page mushaf here made the line
          // invisible (page 3 of 604 is half a percent); the juz's own span
          // moves visibly with every page.
          IgnorePointer(
            child: Semantics(
              label: 'الجزء ${mushafJuzOfPage(page)}',
              value: 'صفحة $page',
              child: SizedBox(
                width: double.infinity,
                height: 3,
                child: LinearProgressIndicator(
                  value: _readerProgress(page),
                  minHeight: 3,
                  backgroundColor: Colors.transparent,
                  color: tokens.pri,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Progress through the juz containing [page], 0..1.
double _readerProgress(int page) {
  final safe = clampMushafPage(page);
  final juz = mushafJuzOfPage(safe);
  final start = kMushafAjza[juz - 1].startPage;
  final end = juz < kMushafAjza.length
      ? kMushafAjza[juz].startPage - 1
      : kMushafPageCount;
  final span = end - start + 1;
  if (span <= 0) return 0;
  return ((safe - start + 1) / span).clamp(0.0, 1.0);
}

/// One round action in the chrome, at a comfortable tap target.
class _ChromeIconButton extends StatelessWidget {
  const _ChromeIconButton({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onPressed,
    this.onLongPress,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onPressed;

  /// A second, quieter action (the bookmark button's saved list).
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    onLongPress: onLongPress,
    iconSize: 21,
    color: color,
    tooltip: tooltip,
    icon: Icon(icon),
  );
}

/// The temporary bottom bar: a slim scrubber, and «إنهاء الورد» in a wird.
class _ReaderBottomBar extends StatelessWidget {
  const _ReaderBottomBar({
    required this.page,
    required this.onSeek,
    required this.onSeekStart,
    required this.onSeekEnd,
    required this.onQuickSettings,
    required this.onFinish,
  });

  /// The bar's own height, before the system's bottom inset: the floating
  /// recitation card keeps this much clear so it never lands on the chrome.
  static const double height = 74;

  final int page;
  final ValueChanged<int> onSeek;

  /// The finger has touched the scrubber: the chrome must stay up until it is
  /// released, however long the drag lasts.
  final VoidCallback onSeekStart;

  /// The finger has left the scrubber: the idle timer may start again.
  final VoidCallback onSeekEnd;

  final VoidCallback onQuickSettings;
  final VoidCallback? onFinish;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return _ChromeSurface(
      border: Border(top: BorderSide(color: tokens.line)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // The scrubber no longer spans the bar: the free end belongs to
              // the reader's own quick settings, which is what makes the bar
              // useful rather than just a ruler.
              Row(
                children: <Widget>[
                  Expanded(
                    child: _PageScrubber(
                      page: page,
                      onSeek: onSeek,
                      onSeekStart: onSeekStart,
                      onSeekEnd: onSeekEnd,
                    ),
                  ),
                  const SizedBox(width: 4),
                  _ChromeIconButton(
                    icon: Lu.slidersHorizontal,
                    color: tokens.ink,
                    tooltip: l10n.readerQuickSettings,
                    onPressed: onQuickSettings,
                  ),
                ],
              ),
              if (onFinish != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: KhatwaGoldButton(
                    label: l10n.finishWirdFromReader,
                    icon: LucideIcons.circleCheck,
                    onPressed: onFinish,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The page scrubber — a 604-page slider that has to feel like a finger, not a
/// form control.
///
/// Three things keep it light, because it was the slowest touch in the app:
///
/// * the drag state lives **here**, not in the bar, so a moving finger rebuilds
///   one `Slider` — not the quick-settings button and «إنهاء الورد» with it;
/// * the `SliderThemeData` is built once per theme, instead of a `copyWith` on
///   every frame, and the page bubble is one cached string per page instead of
///   an ICU format on every frame;
/// * the Material 3 slider paints **one tick mark per division** — 603 of them
///   on a 604-page mushaf — so they are switched off. On a weak GPU that was
///   the whole jank: the thumb lagged behind the finger.
///
/// Only the release jumps: `onChanged` moves the preview, one page per seek.
class _PageScrubber extends StatefulWidget {
  const _PageScrubber({
    required this.page,
    required this.onSeek,
    required this.onSeekStart,
    required this.onSeekEnd,
  });

  final int page;
  final ValueChanged<int> onSeek;
  final VoidCallback onSeekStart;
  final VoidCallback onSeekEnd;

  @override
  State<_PageScrubber> createState() => _PageScrubberState();
}

class _PageScrubberState extends State<_PageScrubber> {
  /// The page the finger is on while dragging; null when idle.
  double? _seeking;

  /// The bubble's text, rebuilt only when the page under the finger changes.
  int _labelPage = 0;
  String? _label;

  SliderThemeData? _theme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tokens = KhatwaTokens.of(context);
    _theme = SliderTheme.of(context).copyWith(
      trackHeight: 2,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      activeTrackColor: tokens.pri,
      inactiveTrackColor: tokens.line,
      thumbColor: tokens.pri,
      tickMarkShape: SliderTickMarkShape.noTickMark,
    );
  }

  String _labelFor(int page) {
    final cached = _label;
    if (cached != null && _labelPage == page) return cached;
    final l10n = AppLocalizations.of(context);
    _labelPage = page;
    return _label = l10n.readerPageOf(l10n.page, page, kMushafPageCount);
  }

  @override
  Widget build(BuildContext context) {
    final value = (_seeking ?? widget.page.toDouble()).clamp(
      1.0,
      kMushafPageCount.toDouble(),
    );
    return RepaintBoundary(
      child: SliderTheme(
        data: _theme ?? const SliderThemeData(),
        child: Slider(
          value: value,
          min: 1,
          max: kMushafPageCount.toDouble(),
          divisions: kMushafPageCount - 1,
          label: _labelFor(value.round()),
          onChanged: (next) => setState(() => _seeking = next),
          // The bar must never disappear under a finger that is still holding
          // or dragging it: the first touch stops the auto-hide timer, and only
          // the release restarts it.
          onChangeStart: (_) => widget.onSeekStart(),
          onChangeEnd: (next) {
            setState(() => _seeking = null);
            widget.onSeek(next.round());
            widget.onSeekEnd();
          },
        ),
      ),
    );
  }
}

/// The translucent surface the overlay bars are drawn on.
///
/// No `BackdropFilter` here on purpose: the page behind is a full-screen
/// bitmap, and blurring it is a `saveLayer` on every frame of the fade.
class _ChromeSurface extends StatelessWidget {
  const _ChromeSurface({required this.child, required this.border});

  final Widget child;
  final Border border;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.card.withValues(alpha: 0.94),
        border: border,
      ),
      child: child,
    );
  }
}

/// «المزيد» — the two things worth reaching from inside a page without
/// leaving it: a jump, and the page itself as a shareable image. The bookmark
/// list rides along, because that is the other thing a reader comes back for.
class _ReaderMenuSheet extends StatelessWidget {
  const _ReaderMenuSheet({required this.rows});

  /// The entries, in order. The sheet only draws them: every callback is the
  /// reader's own, so nothing here needs a context of its own.
  final List<_ReaderMenuRow> rows;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: tokens.line,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            ...rows,
          ],
        ),
      ),
    );
  }
}

/// The reader's quick settings: the three directions, a zoom reset, and the
/// bookmark list. The current direction is checked, so the sheet always says
/// where the reader stands.
class _ReaderSettingsSheet extends StatelessWidget {
  const _ReaderSettingsSheet({
    required this.direction,
    required this.onDirection,
  });

  final ReadingDirection direction;
  final ValueChanged<ReadingDirection> onDirection;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = KhatwaTokens.of(context);
    final labels = <ReadingDirection, String>{
      ReadingDirection.down: l10n.scrollDown,
      ReadingDirection.right: l10n.scrollRight,
      ReadingDirection.left: l10n.scrollLeft,
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: tokens.line,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.readerQuickSettings,
              style: KhatwaText.rowTitle(tokens.ink),
            ),
            const SizedBox(height: 2),
            Text(l10n.scrollDirectionSub, style: KhatwaText.body(tokens.muted)),
            const SizedBox(height: 8),
            for (final entry in labels.entries)
              _ReaderMenuRow(
                icon: entry.key.icon,
                label: entry.value,
                trailing: entry.key == direction
                    ? Icon(Lu.check, size: 18, color: tokens.pri)
                    : null,
                onTap: () {
                  // Persisted the moment it is picked: it survives a relaunch
                  // and the pager follows it at once.
                  onDirection(entry.key);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// One row in either reader sheet: a glyph, a name, and an optional trailing
/// mark (the chosen direction).
class _ReaderMenuRow extends StatelessWidget {
  const _ReaderMenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: tokens.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KhatwaText.rowTitle(tokens.ink),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}
