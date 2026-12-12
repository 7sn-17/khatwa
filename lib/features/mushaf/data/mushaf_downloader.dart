import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';
import 'package:khatwa/features/mushaf/data/mushaf_page_store.dart';

/// Fills the phone with the mushaf, silently, in priority order.
///
/// It starts the first time the mushaf is actually used — a page is opened, or
/// the Mushaf tab is built — and then keeps going on its own until all
/// [kMushafPageCount] pages are saved. It never asks the user anything, never
/// blocks a screen, and never tries to describe the connection: a page that
/// cannot be fetched right now is simply fetched again later.
///
/// The queue is **derived from the disk**, not from a saved file: it is "every
/// page that is not on the phone yet", so an interrupted session resumes
/// exactly where it stopped — across a background kill, an app restart or a
/// phone restart — and there is no queue file that can go stale.
class MushafDownloader {
  /// Creates a downloader over [store].
  MushafDownloader(this.store);

  /// How many pages may be in flight at once.
  ///
  /// Small on purpose: three parallel requests keep a weak link busy without
  /// flooding it. The page the user is looking at is fetched outside this
  /// limit, so it always pre-empts the sweep.
  static const int maxConcurrent = 3;

  /// The priority buckets, lowest first.
  static const int priorityCurrent = 0;
  static const int priorityWird = 1;
  static const int priorityNeighbour = 2;
  static const int priorityVisible = 3;
  static const int prioritySweep = 4;

  /// How long the sweep waits before trying again after a failure. It doubles
  /// while the failures continue and resets on the first success.
  static const Duration initialPenalty = Duration(seconds: 30);

  /// The longest the sweep will wait between attempts.
  static const Duration maxPenalty = Duration(minutes: 10);

  /// The page store every download goes through.
  final MushafPageStore store;

  /// Bumps whenever a page lands, so a screen that is waiting for a page can
  /// re-read the store: the page appears by itself when it arrives.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static final Stopwatch _clock = Stopwatch()..start();

  /// The pages a download is running for. A set, not a map of futures: the
  /// pages are all that is ever asked of it, and a Future-typed value would be
  /// silently discarded on every check.
  final Set<int> _inFlight = <int>{};
  final Map<int, int> _scores = <int, int>{};
  final Map<int, MushafDownloadFailure> _failures =
      <int, MushafDownloadFailure>{};

  Set<int>? _remaining;
  Timer? _timer;
  Duration _penalty = initialPenalty;

  /// The whole sweep stops until this moment after a failure.
  ///
  /// It has to be the sweep, not the file: when the connection is gone every
  /// page fails, so a per-page wait would leave the other 600 pages free to be
  /// attempted, and the app would walk the whole mushaf against a dead link.
  Duration _blockedUntil = Duration.zero;
  bool _started = false;
  bool _disposed = false;
  MushafPageStats? _stats;
  int _statsRevision = -1;

  /// Whether every page of the mushaf is on the phone.
  bool get isComplete => _queue.isEmpty;

  /// The pages that still have to be fetched.
  Set<int> get _queue {
    var queue = _remaining;
    if (queue == null) {
      queue = <int>{
        for (var page = 1; page <= kMushafPageCount; page++)
          if (!store.hasPage(page)) page,
      };
      _remaining = queue;
    }
    return queue;
  }

  /// Starts the background sweep. Idempotent.
  void start() {
    if (_disposed || _started) return;
    _started = true;
    scheduleMicrotask(_pump);
  }

  /// Asks for [pages] to be fetched, soonest first, in [priority] order.
  void hint(Iterable<int> pages, {required int priority}) {
    var order = 0;
    for (final page in pages) {
      final score = priority * 1000000 + order.clamp(0, 999999);
      _scoreFor(clampMushafPage(page), score);
      order++;
    }
    start();
  }

  /// Asks for one page now — the page on screen, or a tapped thumbnail.
  void request(int page) {
    _scoreFor(clampMushafPage(page), priorityCurrent * 1000000);
    start();
  }

  /// Fetches one page **now** and waits for it.
  ///
  /// [request] only queues work for the sweep, which is what the reader wants
  /// (it repaints when the page lands). An action that cannot continue without
  /// the file — sharing the page as an image — must await it instead, and must
  /// bump [revision] exactly like the sweep does so every open screen sees it.
  Future<MushafPageDownload> fetchNow(int page) async {
    final wanted = clampMushafPage(page);
    final result = await store.download(wanted);
    if (result.isSaved) {
      _failures.remove(wanted);
      _queue.remove(wanted);
      _bump();
    } else {
      _failures[wanted] = result.failure ?? MushafDownloadFailure.offline;
    }
    return result;
  }

  /// Why [page] could not be fetched, or null when nothing failed — and also
  /// null for a failure the server itself answered with, which is never shown
  /// to the user as a connection problem.
  MushafDownloadFailure? failureFor(int page) {
    final failure = _failures[page];
    return failure == MushafDownloadFailure.unavailable ? null : failure;
  }

  /// How many pages are saved and how much disk they take. Cached until the
  /// next page lands.
  MushafPageStats get stats {
    if (_stats == null || _statsRevision != revision.value) {
      _stats = store.stats();
      _statsRevision = revision.value;
    }
    return _stats!;
  }

  /// Stops the sweep and drops its timer.
  ///
  /// The HTTP client is deliberately **not** closed: it belongs to the
  /// process, and a request is often still in flight when a screen goes away.
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }

  void _scoreFor(int page, int score) {
    final existing = _scores[page];
    if (existing == null || score < existing) _scores[page] = score;
  }

  void _pump() {
    if (_disposed) return;
    final now = _clock.elapsed;
    while (_inFlight.length < maxConcurrent) {
      final page = _next(now);
      if (page == null) break;
      _launch(page);
    }
    _arm(now);
  }

  /// The page to fetch next: the lowest score among what is left, skipping the
  /// pages that are being fetched and the ones still serving their penalty.
  int? _next(Duration now) {
    if (now < _blockedUntil) return null;
    int? best;
    var bestScore = 1 << 30;
    for (final page in _queue) {
      if (_inFlight.contains(page)) continue;
      final score = _scores[page] ?? prioritySweep * 1000000 + page;
      if (score < bestScore) {
        bestScore = score;
        best = page;
      }
    }
    return best;
  }

  void _launch(int page) {
    _scores.remove(page);
    _inFlight.add(page);
    unawaited(
      store.download(page).then((result) {
        _inFlight.remove(page);
        if (result.isSaved) {
          _failures.remove(page);
          _queue.remove(page);
          _penalty = initialPenalty;
          _bump();
        } else {
          _failures[page] = result.failure ?? MushafDownloadFailure.offline;
          _blockedUntil = _clock.elapsed + _penalty;
          if (_penalty < maxPenalty) _penalty = _penalty * 2;
        }
        _pump();
      }),
    );
  }

  /// Wakes the sweep when its block runs out. A candidate that is ready right
  /// now was already launched by the last pump, so nothing else needs arming.
  void _arm(Duration now) {
    _timer?.cancel();
    _timer = null;
    if (_inFlight.isNotEmpty) return;
    if (now < _blockedUntil) {
      final wait = _blockedUntil - now;
      _timer = Timer(wait + const Duration(milliseconds: 20), _pump);
    }
  }

  void _bump() {
    revision.value++;
    _stats = null;
  }
}
