import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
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
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_done_card.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_glass_sheet.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_share_image.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_sheets.dart';
import 'package:khatwa/features/mushaf/presentation/qcf_page_view.dart';
import 'package:khatwa/features/mushaf/presentation/reader_chrome.dart';
import 'package:khatwa/features/mushaf/presentation/recitation_card.dart';
import 'package:khatwa/features/mushaf/presentation/tafsir_sheet.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mazayada_provider.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
import 'package:khatwa/logic/providers/reading_activity_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/logic/services/mazayada_session_store.dart';
import 'package:khatwa/logic/services/offline_sync_service.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:khatwa/ui/widgets/design/wird_message.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// Which glass reader panel is open over the page, if any.
enum _ReaderPanel { none, menu, themes, goTo }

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

class _MushafReaderScreenState extends ConsumerState<MushafReaderScreen>
    with WidgetsBindingObserver {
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
  Color _warmInk = const Color(0xFF14110B);
  Size _warmSize = Size.zero;
  double _warmSafeTop = 0;
  double _warmSafeBottom = 0;
  double _warmPixelRatio = 1;

  Timer? _hideTimer;
  Timer? _warmDelay;

  /// One page counts as read only after twenty-five continuous seconds on it.
  /// A single cancellable timer per page — no periodic ticker, no setState per
  /// second — handles both live progress and mazayada pages, so the battery and
  /// CPU stay idle while the member reads.
  static const Duration _livePageDwell = Duration(seconds: 25);
  Timer? _liveTimer;
  int? _livePage;
  bool _chromeVisible = true;
  bool _chromeHiddenForDrag = false;
  bool _dragChromeCandidate = false;
  bool _zoomed = false;
  bool _gestureActive = false;
  _ReaderPanel _panel = _ReaderPanel.none;
  ReadingDirection _readingDirection = ReadingDirection.fallback;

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

  /// The member has turned/navigated at least once (so a late account reconcile
  /// must not yank the page away from under them).
  bool _userNavigated = false;

  /// Guard for the exit path that saves the page and closes an open session.
  bool _leavingReader = false;

  late final MushafReadingPosition _positionController;
  late final OfflineSyncEngine _offlineEngine;
  MazayadaSession? _latestSession;

  /// How far the current gesture has travelled along that axis.
  ///
  /// The pager itself never receives the gesture: the zoomable page above it
  /// does, because a scale recogniser always claims a single-finger drag. So
  /// the turn is decided here, when the gesture ends, and performed as an
  /// animation - which is also why a zoomed gesture only ever pans.
  double _swipe = 0;

  ReadingDirection get _direction => _readingDirection;

  /// Stops any pending or in-flight neighbour warm-up. Called on the gesture
  /// path so rasterising a neighbour never competes with the member's finger.
  void _cancelWarm() {
    _warmDelay?.cancel();
    _warmDelay = null;
    _warmTimer?.cancel();
    _warmTimer = null;
    _warmGeneration++;
  }

  ReaderTheme get _readerTheme => resolveReaderTheme(
    ref.read(readerThemeControllerProvider),
    Theme.of(context).brightness,
  );

  void _setPanel(_ReaderPanel panel) {
    _hideTimer?.cancel();
    setState(() {
      _panel = panel;
      if (panel != _ReaderPanel.none) _chromeVisible = true;
    });
    if (panel == _ReaderPanel.none) _scheduleHide();
  }

  void _closePanel() => _setPanel(_ReaderPanel.none);

  void _toggleMenu() => _setPanel(
    _panel == _ReaderPanel.menu ? _ReaderPanel.none : _ReaderPanel.menu,
  );

  Future<void> _selectReaderTheme(ReaderTheme theme) =>
      ref.read(readerThemeControllerProvider.notifier).setTheme(theme);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _positionController = ref.read(mushafReadingPositionProvider.notifier);
    _offlineEngine = ref.read(offlineSyncProvider);
    final highlight = widget.highlightLocation;
    if (highlight != null) _seed = QcfSeed(highlight);
    // One reading position for every entry point: the last page the member
    // stopped on (wird, mazayada session, pledged bid, free reading) is the
    // resume page. The caller's page is only the fallback for someone who has
    // never read; explicit navigation (resumeFromSaved=false) still opens the
    // exact page it names.
    final position = ref.read(mushafReadingPositionProvider.notifier);
    final saved = widget.resumeFromSaved ? position.cachedRecord() : null;
    if (widget.resumeFromSaved) {
      _page = resolveReaderStartPage(
        savedPage: saved?.page,
        savedAt: saved?.updatedAt,
        fallbackPage: widget.initialPage,
        wirdPages: widget.wirdPages,
        now: DateTime.now(),
      );
    } else {
      _page = clampMushafPage(widget.initialPage);
      if (widget.wirdPages.isNotEmpty) {
        final first = widget.wirdPages.reduce((a, b) => a < b ? a : b);
        final last = widget.wirdPages.reduce((a, b) => a > b ? a : b);
        if (_page < first || _page > last) _page = first;
      }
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
    if (widget.resumeFromSaved) {
      // The account may be newer than this device (a second phone, or a fresh
      // install): follow it once it answers, as long as the member has not
      // already started turning pages here.
      unawaited(_followAccountPosition());
    }
    _readingDirection = ref.read(readingDirectionControllerProvider);
    _transform.addListener(_onTransform);
    // Mushaf pages are big scans: a handful in the cache is plenty, and capping
    // it is what keeps a long reading session flat in memory.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;
    // The two images a page can carry, decoded before a page that needs one
    // is swiped to: a first decode inside the turn is one more hitch in it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(recoverOpenMazayadaSessionsProvider.future));
      _scheduleLivePage(_page);
      // Let the route entrance finish before rasterising neighbours; warming
      // on the opening frame was competing with the page transition itself.
      _warmDelay?.cancel();
      _warmDelay = Timer(const Duration(milliseconds: 320), () {
        if (mounted && _panel == _ReaderPanel.none) {
          _scheduleNeighbourWarm(_page);
        }
      });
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
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _cancelLivePage();
    _warmDelay?.cancel();
    _warmTimer?.cancel();
    _warmGeneration++;
    // Last-chance fallback for a route removed without the exit handler: keep
    // the current page locally and close an open mazayada session.
    unawaited(_positionController.saveNow(_page, waitForUpload: false));
    final assignmentId = widget.assignmentId;
    if (assignmentId != null) {
      try {
        final store = MazayadaSessionStore(_offlineEngine.preferences);
        final stored = store.readOpen(assignmentId);
        if (stored != null) {
          final live = _latestSession;
          final session =
              live != null &&
                  live.assignmentId == assignmentId &&
                  live.pages.length >= stored.pages.length
              ? live
              : stored;
          unawaited(store.clearOpen(assignmentId));
          if (session.isToday && session.pages.isNotEmpty) {
            final key =
                '${session.assignmentId}:'
                '${session.startedAt.microsecondsSinceEpoch}';
            unawaited(
              _offlineEngine.recordMazayadaSession(
                assignmentId: session.assignmentId,
                groupId: session.groupId,
                pages: session.pages,
                startedAt: session.startedAt,
                idempotencyKey: key,
              ),
            );
          }
        }
      } on Object {
        // Best effort while the widget tree is going away.
      }
    }
    _transform
      ..removeListener(_onTransform)
      ..dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // Leaving the app saves the current page immediately and closes any
      // open mazayada session so it cannot keep counting afterwards.
      _cancelLivePage();
      unawaited(_positionController.saveNow(_page, waitForUpload: false));
      unawaited(_closeMazayadaOnBackground());
    } else if (state == AppLifecycleState.inactive) {
      _cancelLivePage();
      unawaited(_positionController.saveNow(_page, waitForUpload: false));
    } else if (state == AppLifecycleState.resumed) {
      _scheduleLivePage(_page);
    }
  }

  Future<void> _closeMazayadaOnBackground() async {
    final assignmentId = widget.assignmentId;
    if (assignmentId == null) return;
    try {
      final provider = mazayadaSessionControllerProvider(assignmentId);
      if (ref.read(provider) != null) {
        await ref.read(provider.notifier).end();
      }
    } on Object {
      // Best effort; the next open recovers any persisted open session.
    }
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

  /// Follows the account's position when it is newer than this device (a
  /// second phone, or a fresh install), unless the member already turned a
  /// page here. One rule for every opening, wird included.
  Future<void> _followAccountPosition() async {
    final controller = ref.read(mushafReadingPositionProvider.notifier);
    final page = await controller.reconciled();
    if (!mounted || _userNavigated) return;
    final record = controller.cachedRecord();
    final target = resolveReaderStartPage(
      savedPage: record?.page ?? page,
      savedAt: record?.updatedAt,
      fallbackPage: widget.initialPage,
      wirdPages: widget.wirdPages,
      now: DateTime.now(),
    );
    if (target == _page) return;
    _goTo(target);
  }

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _onPageChanged(int index) {
    final page = clampMushafPage(index + 1);
    _page = page;
    // While the finger is turning a page the chrome steps aside and nothing
    // visible depends on the page number; rebuilding the reader at the halfway
    // point of a drag was one more hitch inside the swipe. The settle commits
    // the page and refreshes the chrome once.
    if (!_gestureActive && (_chromeVisible || _panel != _ReaderPanel.none)) {
      setState(() {});
    }
    // The reading position and the wird's progress are committed when the pages
    // settle (see [_commitPage]): this fires at the halfway point of a drag,
    // and a page the member pulled back is a page nobody read.
    if (!_gestureActive) _scheduleHide();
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
    _cancelWarm();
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
    // A jump is deliberate navigation, but the page still joins live progress
    // and any open mazayada only after its own 25-second dwell.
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
    _gestureActive = true;
    _swipe = 0;
    // The gesture path must stay light: no rasterising warm-up and no chrome
    // timer rebuilding while the finger is turning the page.
    _cancelWarm();
    _cancelLivePage();
    _hideTimer?.cancel();
    _dragChromeCandidate =
        !_zoomed && _chromeVisible && _panel == _ReaderPanel.none;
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
  ///
  /// The moment a real drag begins, the glass chrome steps aside: a blur layer
  /// recomputing over a moving page on every frame was the cost that made the
  /// swipe feel heavy. It returns smoothly when the page settles.
  void _onGestureUpdate(ScaleUpdateDetails details) {
    _swipe += _direction.isVertical
        ? details.focalPointDelta.dy
        : details.focalPointDelta.dx;
    if (_zoomed || !_pages.hasClients) return;
    if (_dragChromeCandidate && _swipe.abs() > 6) {
      _dragChromeCandidate = false;
      _chromeHiddenForDrag = true;
      setState(() => _chromeVisible = false);
    }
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
    _gestureActive = false;
    final travel = _travel;
    _swipe = 0;
    if (_zoomed || !_pages.hasClients) {
      _finishDragChrome();
      return;
    }
    final position = _pages.position;
    final viewport = position.viewportDimension;
    if (viewport <= 0) {
      _finishDragChrome();
      return;
    }
    final flick = _direction.isVertical
        ? details.velocity.pixelsPerSecond.dy
        : details.velocity.pixelsPerSecond.dx;
    final flung = _direction.reversed ? flick : -flick;
    final page = _pages.page;
    if (page == null) {
      _finishDragChrome();
      return;
    }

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
    _finishDragChrome();
    if (_chromeVisible && _panel == _ReaderPanel.none) _scheduleHide();
  }

  /// Brings the chrome back after a page drag and refreshes its page label.
  void _finishDragChrome() {
    _dragChromeCandidate = false;
    if (!mounted) return;
    if (_chromeHiddenForDrag) {
      _chromeHiddenForDrag = false;
      setState(() => _chromeVisible = true);
    } else if (_chromeVisible) {
      setState(() {});
    }
  }

  /// Records the page the member has settled on: the account's reading position
  /// and this session's own progress through the wird are committed at settle,
  /// while **reading credit** waits for one 25-second continuous dwell. A page
  /// the member leaves before that — or the page behind the completion window —
  /// is never counted; returning starts the 25 seconds over.
  void _commitPage(int page) {
    _userNavigated = true;
    final changed = page != _committedPage;
    _committedPage = page;
    if (changed) {
      unawaited(_remember(page));
      _cancelLivePage();
      _scheduleLivePage(page);
      _noteReading(page);
      // The member has settled and is reading: this is the idle moment the
      // next page's glyphs are rasterised in, so the swipe that follows does
      // not pay for them.
      _scheduleNeighbourWarm(page);
    } else {
      // A cancelled drag back to the same page restarts its continuous dwell.
      _cancelLivePage();
      _scheduleLivePage(page);
    }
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
    _warmTimer = Timer(const Duration(milliseconds: 80), () {
      if (!mounted || generation != _warmGeneration) return;
      // Light priority hints at idle, then the heavier glyph warm-up; both are
      // cancelled the moment a new gesture starts.
      _warm(page);
      unawaited(_warmNeighbours(page, generation));
    });
  }

  Future<void> _warmNeighbours(int page, int generation) async {
    try {
      if (!mounted || generation != _warmGeneration) return;
      final dark = _warmDark;
      final ink = _warmInk;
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
          ink: ink,
          pixelRatio: pixelRatio,
          isCancelled: stale,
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
    if (_panel != _ReaderPanel.none) return;
    if (_gestureActive || !_chromeVisible) return;
    _hideTimer?.cancel();
    _hideTimer = Timer(_chromeLinger, () {
      if (mounted && _panel == _ReaderPanel.none) {
        setState(() => _chromeVisible = false);
      }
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
    if (_panel != _ReaderPanel.none) {
      _closePanel();
      return;
    }
    setState(() => _chromeVisible = !_chromeVisible);
    if (_chromeVisible) _scheduleHide();
  }

  /// An ayah was tapped: the chrome steps aside for the selection's own bar.
  ///
  /// Only ever hides — a tap that marks an ayah must not also toggle the
  /// chrome back on, or the bar would land under the top bar.
  void _onSelect() {
    _hideTimer?.cancel();
    if (_panel != _ReaderPanel.none || _chromeVisible) {
      setState(() {
        _panel = _ReaderPanel.none;
        _chromeVisible = false;
      });
    }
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
  Future<void> _openBookmarks() async {
    _closePanel();
    // The ayah list needs the index to know which page a saved ayah lives on;
    // asking for it now means the tap that follows is instant.
    unawaited(ref.read(qcfSearchWarmupProvider.future));
    await showMushafBookmarksSheet(
      context,
      onOpenPage: _goTo,
      onOpenAyah: _openBookmarkAyah,
    );
    if (mounted && _chromeVisible && _panel == _ReaderPanel.none) {
      _scheduleHide();
    }
  }

  /// Jumps to a bookmarked ayah and marks it, so the member sees where they
  /// landed (the same selection the reader's own double tap makes).
  Future<void> _openBookmarkAyah(String location) async {
    final ayah = await ref.read(qcfAyahAtProvider(location).future);
    if (!mounted || ayah == null) return;
    if (!_transform.value.isIdentity()) {
      _transform.value = Matrix4.identity();
      _zoomed = false;
    }
    _cancelWarm();
    setState(() {
      _seed = QcfSeed(location);
      _panel = _ReaderPanel.none;
      _chromeVisible = false;
    });
    if (ayah.page != _page) _goTo(ayah.page);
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

  /// Opens the glass «الانتقال إلى صفحة» picker.
  void _openGoToPanel() => _setPanel(_ReaderPanel.goTo);

  void _confirmGoTo(int page) {
    _setPanel(_ReaderPanel.none);
    _goTo(page);
  }

  /// Opens the glass reader-appearance picker.
  void _openAppearance() => _setPanel(_ReaderPanel.themes);

  /// Opens the approved tafsir sheet for every ayah printed on this page.
  Future<void> _openTafsirForPage() async {
    _closePanel();
    try {
      final runtime = await ref.read(qcfRuntimeProvider.future);
      final page = await runtime.data.page(_page);
      final locations = <String>[];
      for (final line in page.lines) {
        for (final word in line.words) {
          if (word.location.isEmpty) continue;
          if (!locations.contains(word.location)) locations.add(word.location);
        }
      }
      if (!mounted || locations.isEmpty) return;
      await showTafsirSheet(
        context,
        locations: locations,
        page: _page,
        readerTheme: _readerTheme,
      );
    } on Object {
      if (mounted) {
        KhatwaToast.show(
          context,
          title: AppLocalizations.of(context).tafsirLoadFailed,
          type: ToastType.error,
        );
      }
    }
    if (mounted && _chromeVisible && _panel == _ReaderPanel.none) {
      _scheduleHide();
    }
  }

  /// Starts the existing recitation player on this page, or stops it when it
  /// is already active.
  Future<void> _toggleRecitationForPage() async {
    _closePanel();
    final controller = ref.read(recitationControllerProvider.notifier);
    if (ref.read(recitationControllerProvider).active) {
      await controller.stop();
      if (mounted && _chromeVisible && _panel == _ReaderPanel.none) {
        _scheduleHide();
      }
      return;
    }
    try {
      final runtime = await ref.read(qcfRuntimeProvider.future);
      final page = await runtime.data.page(_page);
      String? first;
      for (final line in page.lines) {
        if (!line.isText) continue;
        for (final word in line.words) {
          if (!word.isVerseEnd && word.location.isNotEmpty) {
            first = word.location;
            break;
          }
        }
        if (first != null) break;
      }
      if (!mounted || first == null) return;
      _startRecitation(first);
    } on Object {
      // Bundled page data is local; an unexpected failure simply leaves the
      // reader where it is.
    }
    if (mounted && _chromeVisible && _panel == _ReaderPanel.none) {
      _scheduleHide();
    }
  }

  /// Copies the page's Quran text (plain text, not glyph codes) and confirms.
  Future<void> _copyPage() async {
    _closePanel();
    final l10n = AppLocalizations.of(context);
    try {
      final runtime = await ref.read(qcfRuntimeProvider.future);
      final page = await runtime.data.page(_page);
      final buffer = StringBuffer();
      for (final line in page.lines) {
        if (line.type == QcfLineType.basmala) {
          if (buffer.isNotEmpty) buffer.write('\n');
          buffer.write('بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ');
          continue;
        }
        if (!line.isText) continue;
        final parts = <String>[];
        for (final word in line.words) {
          if (word.isVerseEnd) {
            if (word.text.isNotEmpty) parts.add('﴿${word.text}﴾');
          } else if (word.text.isNotEmpty) {
            parts.add(word.text);
          }
        }
        if (parts.isEmpty) continue;
        if (buffer.isNotEmpty) buffer.write('\n');
        buffer.write(parts.join(' '));
      }
      if (!mounted) return;
      await Clipboard.setData(ClipboardData(text: buffer.toString()));
      if (!mounted) return;
      KhatwaToast.show(context, title: l10n.readerPageCopied, icon: Lu.copy);
    } on Object {
      // Nothing was claimed on failure.
    }
    if (mounted && _chromeVisible && _panel == _ReaderPanel.none) {
      _scheduleHide();
    }
  }

  /// The progress pill's settings button: existing reading settings.
  Future<void> _openQuickSettings() async {
    _closePanel();
    final theme = _readerTheme;
    await showMushafGlassSheet<void>(
      context: context,
      theme: theme,
      maxHeightFactor: 0.55,
      builder: (_) => _ReaderSettingsSheet(
        theme: theme,
        direction: ref.read(readingDirectionControllerProvider),
        onDirection: (direction) => unawaited(_setDirection(direction)),
      ),
    );
    if (mounted && _chromeVisible && _panel == _ReaderPanel.none) {
      _scheduleHide();
    }
  }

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
  /// Schedules the one 25-second dwell timer for [page]. [startedAt] lets the
  /// completion window count from the moment «مزايدة» was pressed while the
  /// wird-finish request was in flight.
  void _scheduleLivePage(int page, {DateTime? startedAt}) {
    _liveTimer?.cancel();
    _liveTimer = null;
    _livePage = page;
    if (widget.assignmentId == null) return;
    var remaining = _livePageDwell;
    if (startedAt != null) {
      remaining = _livePageDwell - DateTime.now().difference(startedAt);
      if (remaining.isNegative) remaining = Duration.zero;
    }
    _liveTimer = Timer(remaining, () {
      if (!mounted || _livePage != page) return;
      _liveTimer = null;
      _recordLivePage(page);
      final assignmentId = widget.assignmentId;
      if (assignmentId == null || widget.wirdPages.isEmpty) return;
      if (page <= _wirdEndPage) return;
      unawaited(
        ref
            .read(mazayadaSessionControllerProvider(assignmentId).notifier)
            .markPageDwelt(page),
      );
    });
  }

  void _cancelLivePage() {
    _liveTimer?.cancel();
    _liveTimer = null;
    _livePage = null;
  }

  /// Sends the current page to the server as live reading progress.
  ///
  /// The server validates ownership and day, credits a page once per reading
  /// cycle, moves the current page both ways by its timestamp and only ever
  /// moves the personal pointer forward. Fail-soft: the reader never waits on
  /// the network.
  void _recordLivePage(int page) {
    final assignmentId = widget.assignmentId;
    if (assignmentId == null) return;
    final now = DateTime.now();
    unawaited(
      ref
          .read(readingActivitySyncProvider)
          .recordPage(
            PageReadEvent(
              page: page,
              shownAt: now,
              completedAt: now,
              groupId: widget.groupId,
              assignmentId: assignmentId,
            ),
          ),
    );
  }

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
    // Mazayada pages are added only by the 25-second dwell callback (see
    // _scheduleLivePage), never merely by turning onto the page.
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
    // The page behind the completion window must not keep its dwell timer:
    // choosing «إنهاء الورد» never counts it, and choosing «مزايدة» restarts
    // the 25 seconds from that press.
    _cancelLivePage();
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
        final pressedAt = DateTime.now();
        final started = await _startMazayada();
        if (started && mounted) {
          _cancelLivePage();
          _scheduleLivePage(_page, startedAt: pressedAt);
        }
    }
  }

  /// «مزايدة»: the day's wird is finished first — the very write «إنهاء الورد»
  /// makes, through the same provider اليوم reads, so the two screens can never
  /// disagree about it — and then a session opens and the member reads on.
  Future<bool> _startMazayada() async {
    final groupId = widget.groupId;
    final assignmentId = widget.assignmentId;
    if (groupId == null || assignmentId == null || _startingMazayada) {
      return false;
    }
    final l10n = AppLocalizations.of(context);
    final sessionController = ref.read(
      mazayadaSessionControllerProvider(assignmentId),
    );
    if (sessionController != null) {
      // Already in a session: never replace it and lose its pages.
      return true;
    }
    setState(() => _startingMazayada = true);
    try {
      await ref.read(todayWirdProvider(groupId).notifier).complete();
    } on WirdException catch (error) {
      if (!mounted) return false;
      setState(() => _startingMazayada = false);
      KhatwaToast.show(
        context,
        title: wirdErrorMessage(l10n, error.error),
        type: ToastType.error,
      );
      return false;
    } on Object {
      // The provider queues an offline finish, so this is only reached when the
      // write really failed: say so instead of claiming a session.
      if (!mounted) return false;
      setState(() => _startingMazayada = false);
      KhatwaToast.show(
        context,
        title: l10n.errorGeneric,
        type: ToastType.error,
      );
      return false;
    }
    if (!mounted) return false;
    // The session starts where the member is *reading now* — the page actually
    // on screen — and never behind the wird it follows. Seeding it with
    // `_wirdEndPage + 1` counted a page that had never been displayed (the
    // phantom first page the anti-cheat audit found).
    final fromPage = _page > _wirdEndPage ? _page : _wirdEndPage + 1;
    await ref
        .read(mazayadaSessionControllerProvider(assignmentId).notifier)
        .start(groupId: groupId, fromPage: fromPage);
    if (!mounted) return false;
    setState(() => _startingMazayada = false);
    KhatwaToast.show(
      context,
      title: l10n.mazayadaStarted,
      icon: LucideIcons.gavel,
    );
    return true;
  }

  /// «إنهاء مزايدة»: the session is recorded (or kept for a connection) and the
  /// member goes back to where they came from. Nothing else is asked of them.
  Future<void> _endMazayada() async {
    final assignmentId = widget.assignmentId;
    if (assignmentId == null || _endingMazayada) return;
    _cancelLivePage();
    setState(() => _endingMazayada = true);
    final result = await ref
        .read(mazayadaSessionControllerProvider(assignmentId).notifier)
        .end();
    if (!mounted) return;
    setState(() => _endingMazayada = false);
    _showMazayadaEndToast(result);
    if (result.status == MazayadaEnd.saved ||
        result.status == MazayadaEnd.queued) {
      if (mounted) {
        unawaited(_positionController.saveNow(_page, waitForUpload: false));
        Navigator.of(context).pop();
      }
    }
  }

  void _showMazayadaEndToast(({MazayadaEnd status, int pages}) result) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    switch (result.status) {
      case MazayadaEnd.saved:
        KhatwaToast.show(
          context,
          title: l10n.mazayadaSaved(result.pages),
          icon: LucideIcons.gavel,
        );
      case MazayadaEnd.queued:
        KhatwaToast.show(context, title: l10n.mazayadaPendingSync);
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

  /// Every exit (back, close button, system back) saves the current page
  /// immediately and closes an open mazayada session before popping.
  Future<void> _leaveReader() async {
    if (_leavingReader) return;
    _leavingReader = true;
    _cancelLivePage();
    try {
      await ref
          .read(mushafReadingPositionProvider.notifier)
          .saveNow(_page, waitForUpload: false);
    } on Object {
      // The page is also written on every settle; keep closing.
    }
    final assignmentId = widget.assignmentId;
    if (assignmentId != null) {
      try {
        final provider = mazayadaSessionControllerProvider(assignmentId);
        if (ref.read(provider) != null) {
          final result = await ref.read(provider.notifier).end();
          if (!mounted) return;
          _showMazayadaEndToast(result);
        }
      } on Object {
        // Closing must not be blocked by a refusal.
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop();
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
        // Keep one page either side built and font-ready — enough for the next
        // swipe — without laying out five full pages on the opening frame.
        // The neighbour warm-up stages the next page's glyphs after the route
        // settles, so the opening and the swipe both stay light.
        allowImplicitScrolling: true,
        scrollCacheExtent: const ScrollCacheExtent.viewport(1),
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
    // Captured for the idle neighbour warm-up (see [_warmDark]).
    final theme = resolveReaderTheme(
      ref.watch(readerThemeControllerProvider),
      Theme.of(context).brightness,
    );
    _warmDark = theme.isDark;
    _warmInk = theme.ink;
    _warmSize = MediaQuery.sizeOf(context);
    _warmSafeTop = MediaQuery.viewPaddingOf(context).top;
    _warmSafeBottom = MediaQuery.viewPaddingOf(context).bottom;
    _warmPixelRatio = MediaQuery.devicePixelRatioOf(context);
    // The page-turn direction: the pager below takes its axis from it, and
    // watching it here is what makes a change in the settings sheet rebuild.
    final direction = ref.watch(readingDirectionControllerProvider);
    _readingDirection = direction;
    final l10n = AppLocalizations.of(context);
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
    _latestSession = session;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final safeTop = MediaQuery.viewPaddingOf(context).top;
    final mazayadaOpen = session != null || _startingMazayada;
    final mazayadaHeight = mazayadaOpen
        ? _MazayadaBar.height + bottomInset
        : 0.0;
    // The recitation is a state, not a menu. Its card floats over the page and
    // takes no space from it — the member puts it where they want it — so the
    // page keeps the whole screen even while a recitation is open.
    final reciting = ref.watch(
      recitationControllerProvider.select((state) => state.active),
    );
    final bookmarked = ref.watch(mushafBookmarksProvider).contains(_page);
    final barHeight = mazayadaHeight;
    final chromeBottom = (mazayadaOpen ? barHeight : bottomInset) + 14;
    final panel = _panel;
    final onFinish =
        _page >= lastWirdPage &&
            !wirdCompleted &&
            session == null &&
            widget.onFinishWird != null
        ? () => unawaited(_finishWird())
        : null;
    final panelBottom = chromeBottom + (onFinish != null ? 118 : 64) + keyboard;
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
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (KhatwaOverlays.blockingVisible.value) return;
        unawaited(_leaveReader());
      },
      child: KhatwaBackScope(
        child: Scaffold(
          // The panels are positioned above the keyboard themselves; resizing
          // the whole body as well double-counted the inset and pushed the
          // go-to panel off the top of the screen while typing.
          resizeToAvoidBottomInset: false,
          // The letterbox follows the reader-only theme, never the app's
          // own background.
          backgroundColor: theme.bg.last,
          body: Stack(
            children: <Widget>[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                bottom: barHeight,
                // The page interprets its own taps now: a selection it owns,
                // and the chrome toggle it hands back up (see QcfPageView).
                child: _pager(direction),
              ),
              if (_chromeVisible) ...<Widget>[
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: ReaderChromeTopBar(
                    page: _page,
                    bookmarked: bookmarked,
                    menuActive: panel != _ReaderPanel.none,
                    theme: theme,
                    onClose: () => Navigator.of(context).maybePop(),
                    onToggleBookmark: _toggleBookmark,
                    onShowBookmarks: () => unawaited(_openBookmarks()),
                    onShare: () => unawaited(_sharePage()),
                    onOpenMenu: _toggleMenu,
                  ),
                ),
                Positioned(
                  bottom: chromeBottom,
                  left: 0,
                  right: 0,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (onFinish != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: KhatwaGoldButton(
                              label: l10n.finishWirdFromReader,
                              icon: LucideIcons.circleCheck,
                              onPressed: onFinish,
                            ),
                          ),
                        ReaderProgressPill(
                          theme: theme,
                          page: _page,
                          onSeek: _goTo,
                          onSeekStart: _holdChrome,
                          onSeekEnd: _scheduleHide,
                          onQuickSettings: () =>
                              unawaited(_openQuickSettings()),
                        ),
                      ],
                    ),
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
                    bottomInset: bottomInset + kReaderBottomBarHeight,
                  ),
                ),
              if (_chromeVisible && panel != _ReaderPanel.none) ...<Widget>[
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _closePanel,
                  ),
                ),
                if (panel == _ReaderPanel.menu)
                  PositionedDirectional(
                    top: safeTop + 66,
                    end: 16,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: ReaderMenuPanel(
                        theme: theme,
                        currentThemeLabel: theme.label(l10n),
                        onAppearance: _openAppearance,
                        onGoToPage: _openGoToPanel,
                        onBookmarks: () => unawaited(_openBookmarks()),
                        onTafsir: () => unawaited(_openTafsirForPage()),
                        onRecitation: () =>
                            unawaited(_toggleRecitationForPage()),
                        onCopyPage: () => unawaited(_copyPage()),
                        onSettings: () => unawaited(_openQuickSettings()),
                      ),
                    ),
                  ),
                if (panel == _ReaderPanel.themes)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: panelBottom,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: ReaderThemePickerPanel(
                        theme: theme,
                        selected: theme,
                        onSelect: (candidate) =>
                            unawaited(_selectReaderTheme(candidate)),
                      ),
                    ),
                  ),
                if (panel == _ReaderPanel.goTo)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: panelBottom,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: ReaderGoToPagePanel(
                        theme: theme,
                        currentPage: _page,
                        onConfirm: _confirmGoTo,
                        onCancel: _closePanel,
                      ),
                    ),
                  ),
              ],
            ],
          ),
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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.card.withValues(alpha: 0.94),
        border: Border(top: BorderSide(color: tokens.line)),
      ),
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

/// The reader's quick settings: the three directions, a zoom reset, and the
/// bookmark list. The current direction is checked, so the sheet always says
/// where the reader stands.
class _ReaderSettingsSheet extends StatelessWidget {
  const _ReaderSettingsSheet({
    required this.theme,
    required this.direction,
    required this.onDirection,
  });

  final ReaderTheme theme;
  final ReadingDirection direction;
  final ValueChanged<ReadingDirection> onDirection;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fg = readerChromeFg(theme);
    final muted = fg.withValues(alpha: 0.62);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    final labels = <ReadingDirection, String>{
      ReadingDirection.down: l10n.scrollDown,
      ReadingDirection.right: l10n.scrollRight,
      ReadingDirection.left: l10n.scrollLeft,
    };
    return SafeArea(
      top: false,
      child: Padding(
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
                  color: fg.withValues(alpha: 0.26),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.readerQuickSettings,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              l10n.scrollDirectionSub,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: 13,
                height: 1.5,
                color: muted,
              ),
            ),
            const SizedBox(height: 8),
            for (final entry in labels.entries)
              _ReaderMenuRow(
                theme: theme,
                icon: entry.key.icon,
                label: entry.value,
                trailing: entry.key == direction
                    ? Icon(Lu.check, size: 18, color: active)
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
    required this.theme,
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
  });

  final ReaderTheme theme;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final fg = readerChromeFg(theme);
    final active = theme.glassDark ? kReaderEmeraldBright : kReaderEmerald;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: theme.glassDark ? 0.075 : 0.055),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: fg.withValues(alpha: theme.glassDark ? 0.16 : 0.12),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: <Widget>[
                Icon(icon, size: 20, color: active),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'IBM Plex Sans Arabic',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
