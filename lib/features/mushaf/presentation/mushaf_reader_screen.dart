import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/mushaf/application/mushaf_providers.dart';
import 'package:khatwa/features/mushaf/data/mushaf_downloader.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/mushaf_page_store.dart';
import 'package:khatwa/features/mushaf/data/reading_direction.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_night.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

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
    this.onFinishWird,
    super.key,
  });

  /// The 1-based page to open on.
  final int initialPage;

  /// The pages of the wird this opening belongs to, in order.
  ///
  /// They are the second thing the sweep fetches (right after the page on
  /// screen), and the overlay offers «إنهاء الورد» once the last of them is
  /// reached. Empty when the reader was opened outside a wird — from the Mushaf
  /// tab, say — and then nothing is ever offered.
  final List<int> wirdPages;

  /// Ends the wird in the flow that opened the reader, once the reader closes.
  ///
  /// Deliberately a callback: finishing a wird is the wird flow's own business
  /// (it confirms a pending bid, syncs, celebrates), and merely opening pages
  /// from the Mushaf tab must never do it.
  final Future<void> Function()? onFinishWird;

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
  Timer? _hideTimer;
  bool _chromeVisible = true;
  bool _zoomed = false;

  /// How far a gesture must travel along the pager axis to turn the page.
  static const double _swipeThreshold = 56;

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
    _page = clampMushafPage(widget.initialPage);
    _pages = PageController(initialPage: _page - 1);
    _transform.addListener(_onTransform);
    // Mushaf pages are big scans: a handful in the cache is plenty, and capping
    // it is what keeps a long reading session flat in memory.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;
    _warm(_page);
    // The position is written once the first frame is done: Riverpod refuses a
    // provider write inside a widget life cycle, and an open is not a reason to
    // break the app in debug.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_remember(_page));
    });
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _transform
      ..removeListener(_onTransform)
      ..dispose();
    _pages.dispose();
    super.dispose();
  }

  /// Asks for everything this page needs, in priority order: the page itself,
  /// then the rest of the wird, then its immediate neighbours. File and network
  /// work only — it never rebuilds anything.
  void _warm(int page) {
    final downloader = ref.read(mushafDownloaderProvider)..request(page);
    if (widget.wirdPages.isNotEmpty) {
      downloader.hint(
        widget.wirdPages,
        priority: MushafDownloader.priorityWird,
      );
    }
    downloader.hint(<int>[
      page - 1,
      page + 1,
      page - 2,
      page + 2,
    ], priority: MushafDownloader.priorityNeighbour);
  }

  /// Decodes the neighbours that are already on the phone, so a turn lands on a
  /// ready image instead of decoding in front of the reader.
  void _predecodeNeighbours() {
    for (final page in <int>[_page - 1, _page + 1]) {
      if (page < 1 || page > kMushafPageCount) continue;
      final file = ref.read(mushafPageFileProvider(page));
      if (file == null) continue;
      unawaited(
        precacheImage(
          ResizeImage(FileImage(file), width: _decodeWidth),
          context,
        ),
      );
    }
  }

  /// The width one page is decoded at: the screen's, in physical pixels.
  /// Decoding at more than that is memory spent on pixels nobody can see.
  int get _decodeWidth {
    final size = MediaQuery.sizeOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return (size.width * ratio).round().clamp(320, 4096);
  }

  Future<void> _remember(int page) =>
      ref.read(mushafReadingPositionProvider.notifier).setPage(page);

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _onPageChanged(int index) {
    final page = clampMushafPage(index + 1);
    setState(() => _page = page);
    _warm(page);
    unawaited(_remember(page));
    _scheduleHide();
    // A turn always starts from the whole page.
    _transform.value = Matrix4.identity();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _predecodeNeighbours();
    });
  }

  void _goTo(int page) {
    final target = clampMushafPage(page);
    _pages.jumpToPage(target - 1);
    setState(() => _page = target);
    _warm(target);
    unawaited(_remember(target));
    _scheduleHide();
  }

  void _onGestureStart(ScaleStartDetails details) => _swipe = 0;

  void _onGestureUpdate(ScaleUpdateDetails details) {
    _swipe += _direction.isVertical
        ? details.focalPointDelta.dy
        : details.focalPointDelta.dx;
  }

  /// A gesture that ends at fit scale and travelled far enough turns the page.
  /// One that ends zoomed is a pan, and never turns it.
  void _onGestureEnd(ScaleEndDetails details) {
    final travelled = _direction.reversed ? _swipe : -_swipe;
    _swipe = 0;
    if (_zoomed || travelled.abs() < _swipeThreshold) return;
    final turn = travelled > 0 ? _pages.nextPage : _pages.previousPage;
    unawaited(
      turn(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_chromeLinger, () {
      if (mounted) setState(() => _chromeVisible = false);
    });
  }

  void _toggleChrome() {
    setState(() => _chromeVisible = !_chromeVisible);
    if (_chromeVisible) _scheduleHide();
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

  Future<void> _finishWird() async {
    final finish = widget.onFinishWird;
    if (finish == null) return;
    Navigator.of(context).pop();
    await finish();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    final direction = ref.watch(readingDirectionControllerProvider);
    final lastWirdPage = widget.wirdPages.isEmpty
        ? 0
        : widget.wirdPages.reduce((a, b) => a > b ? a : b);
    return KhatwaBackScope(
      child: Scaffold(
        // The letterbox around a page matches the app's own mode, so a dark
        // reading never shows a bright frame and vice versa.
        backgroundColor: tokens.bg,
        body: Stack(
          children: <Widget>[
            Positioned.fill(
              child: GestureDetector(
                onTap: _toggleChrome,
                // The pager is pinned to left-to-right on purpose: in the
                // Arabic locale an RTL layout would flip a horizontal pager a
                // second time, and the three directions would stop matching
                // their own descriptions.
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: PageView.builder(
                    controller: _pages,
                    scrollDirection: direction.isVertical
                        ? Axis.vertical
                        : Axis.horizontal,
                    reverse: direction.reversed,
                    // The zoomable page owns every gesture; the pager only ever
                    // moves when this screen asks it to (see _onGestureEnd).
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: kMushafPageCount,
                    onPageChanged: _onPageChanged,
                    itemBuilder: (context, index) => _MushafPageImage(
                      page: index + 1,
                      transform: _transform,
                      decodeWidth: _decodeWidth,
                      onDoubleTap: _toggleZoom,
                      onGestureStart: _onGestureStart,
                      onGestureUpdate: _onGestureUpdate,
                      onGestureEnd: _onGestureEnd,
                    ),
                  ),
                ),
              ),
            ),
            if (_chromeVisible) ...<Widget>[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _ReaderTopBar(
                  page: _page,
                  onClose: () => Navigator.of(context).maybePop(),
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: _ReaderBottomBar(
                  page: _page,
                  onSeek: _goTo,
                  onFinish: _page >= lastWirdPage && widget.onFinishWird != null
                      ? () => unawaited(_finishWird())
                      : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One page of the mushaf: the whole printed page, fit to the screen.
class _MushafPageImage extends ConsumerWidget {
  const _MushafPageImage({
    required this.page,
    required this.transform,
    required this.decodeWidth,
    required this.onDoubleTap,
    required this.onGestureStart,
    required this.onGestureUpdate,
    required this.onGestureEnd,
  });

  final int page;
  final TransformationController transform;
  final int decodeWidth;
  final VoidCallback onDoubleTap;
  final GestureScaleStartCallback onGestureStart;
  final GestureScaleUpdateCallback onGestureUpdate;
  final GestureScaleEndCallback onGestureEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final file = ref.watch(mushafPageFileProvider(page));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final image = file == null
        ? _MushafPagePending(page: page)
        : Image.file(
            file,
            fit: BoxFit.contain,
            width: double.infinity,
            height: double.infinity,
            cacheWidth: decodeWidth,
            // A turn must never flash white: the page that is leaving stays
            // until the new one has decoded.
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) {
              // A file that is there but will not decode is thrown away and
              // fetched again — never shown, and never fatal.
              scheduleMicrotask(() {
                ref.read(mushafPageStoreProvider).discard(page);
                ref.read(mushafDownloaderProvider).request(page);
              });
              return _MushafPagePending(page: page);
            },
          );
    final content = RepaintBoundary(
      // Double-tap is handled here rather than inside the viewer: the viewer's
      // own double-tap callback is not part of its API, and a `GestureDetector`
      // that only watches double taps never competes with a drag or a pinch.
      child: GestureDetector(
        onDoubleTap: onDoubleTap,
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
          child: image,
        ),
      ),
    );
    if (!isDark) return content;
    return ColorFiltered(colorFilter: kMushafNightFilter, child: content);
  }
}

/// What is on screen while a page is not (yet) on the phone.
///
/// The plain page ground of the current theme, plus a minimal indicator — and
/// the one connection notice of the whole app, shown only when it is true and
/// blocking: this exact page is not on the phone and nothing can be reached.
/// There is no percentage, no button, and no weak-internet chatter anywhere.
class _MushafPagePending extends ConsumerWidget {
  const _MushafPagePending({required this.page});

  final int page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(mushafRevisionProvider);
    final tokens = KhatwaTokens.of(context);
    final offline =
        ref.watch(mushafDownloaderProvider).failureFor(page) ==
        MushafDownloadFailure.offline;
    return ColoredBox(
      color: tokens.bg,
      child: Center(
        child: offline
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  AppLocalizations.of(context).mushafOffline,
                  textAlign: TextAlign.center,
                  style: KhatwaText.body(tokens.muted),
                ),
              )
            : KhatwaSpinner(color: tokens.pri, size: 22),
      ),
    );
  }
}

/// The temporary top bar: leave, and see exactly where you are.
class _ReaderTopBar extends StatelessWidget {
  const _ReaderTopBar({required this.page, required this.onClose});

  final int page;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final name = l10n.mushafSurahName(
      mushafSurahNames(l10n)[mushafSurahOfPage(page) - 1],
    );
    return _ChromeSurface(
      border: Border(bottom: BorderSide(color: tokens.line)),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 14, 8),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: onClose,
                iconSize: 22,
                color: tokens.ink,
                tooltip: l10n.commonClose,
                icon: const Icon(LucideIcons.x),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KhatwaText.rowTitle(tokens.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.readerPageOf(l10n.page, page, kMushafPageCount),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KhatwaText.rowSub(tokens.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The temporary bottom bar: a slim scrubber, and «إنهاء الورد» in a wird.
class _ReaderBottomBar extends StatefulWidget {
  const _ReaderBottomBar({
    required this.page,
    required this.onSeek,
    required this.onFinish,
  });

  final int page;
  final ValueChanged<int> onSeek;
  final VoidCallback? onFinish;

  @override
  State<_ReaderBottomBar> createState() => _ReaderBottomBarState();
}

class _ReaderBottomBarState extends State<_ReaderBottomBar> {
  /// The page the finger is on while the scrubber is being dragged; null when
  /// nothing is being dragged. Committing only on release means one jump, one
  /// download request and one saved position per seek — not one per pixel.
  double? _seeking;

  @override
  Widget build(BuildContext context) {
    final tokens = KhatwaTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final value = (_seeking ?? widget.page.toDouble())
        .clamp(1, kMushafPageCount.toDouble())
        .toDouble();
    return _ChromeSurface(
      border: Border(top: BorderSide(color: tokens.line)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 16,
                  ),
                  activeTrackColor: tokens.pri,
                  inactiveTrackColor: tokens.line,
                  thumbColor: tokens.pri,
                ),
                child: Slider(
                  value: value,
                  min: 1,
                  max: kMushafPageCount.toDouble(),
                  divisions: kMushafPageCount - 1,
                  label: l10n.readerPageOf(
                    l10n.page,
                    value.round(),
                    kMushafPageCount,
                  ),
                  onChanged: (next) => setState(() => _seeking = next),
                  onChangeEnd: (next) {
                    setState(() => _seeking = null);
                    widget.onSeek(next.round());
                  },
                ),
              ),
              if (widget.onFinish != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: KhatwaGoldButton(
                    label: l10n.finishWirdFromReader,
                    icon: LucideIcons.circleCheck,
                    onPressed: widget.onFinish,
                  ),
                ),
            ],
          ),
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
