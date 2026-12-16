import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack_store.dart';

/// Fills the phone with the 604 page fonts, silently, in priority order.
///
/// It starts when the mushaf is first used — a page is opened, the tab is
/// built, or the member taps «تحميل القرآن» — and keeps going until every
/// font is stored. It never asks the member anything, never blocks a screen,
/// and never describes the connection: a page that cannot be fetched now is
/// fetched later.
///
/// The priority is the whole point: **the wird's pages first**, then the page
/// on screen and its neighbours, then the rest, so a member never waits for
/// the full set to start reading.
///
/// The queue is **derived from the disk** — "every page font not stored yet"
/// — so a background kill, an app restart or a reboot resumes exactly where
/// it stopped, and there is no queue file that can go stale.
class QcfDownloader {
  /// Creates a sweep over [store].
  QcfDownloader(this.store);

  /// How many chunks may be in flight at once.
  ///
  /// Small on purpose: three parallel requests keep a weak link busy without
  /// flooding it. The page on screen is fetched outside this limit, so it
  /// always pre-empts the sweep.
  static const int maxConcurrent = 3;

  /// The lowest score wins: the page on screen, then the wird, then neighbours.
  static const int priorityCurrent = 0;
  static const int priorityWird = 1;
  static const int priorityNeighbour = 2;
  static const int prioritySweep = 4;

  /// How long the sweep waits before trying again after a failure; it doubles
  /// while failures continue and resets on the first success.
  static const Duration initialPenalty = Duration(seconds: 30);

  /// The longest the sweep will wait between attempts.
  static const Duration maxPenalty = Duration(minutes: 10);

  /// The store every chunk goes through.
  final QcfChunkSource store;

  /// Bumps whenever a chunk lands, so a page waiting for its font can re-read
  /// the store and appear by itself.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Whether the sweep is working (for the notification and the settings row).
  final ValueNotifier<bool> running = ValueNotifier<bool>(false);

  /// Whether the member has held the sweep.
  ///
  /// Kept apart from [running] on purpose: a paused sweep is still something
  /// the shade should show — with «متابعة» on it — while a finished or
  /// cancelled one takes the notification away.
  final ValueNotifier<bool> paused = ValueNotifier<bool>(false);

  static final Stopwatch _clock = Stopwatch()..start();

  final Set<int> _inFlight = <int>{};
  final Map<int, int> _scores = <int, int>{};
  final Map<int, QcfChunkFailure> _failures = <int, QcfChunkFailure>{};

  Set<int>? _remaining;
  Timer? _timer;
  Duration _penalty = initialPenalty;

  /// The whole sweep pauses until this moment after a failure: when the link is
  /// gone every page fails, so a per-page wait would walk the whole mushaf
  /// against a dead connection.
  Duration _blockedUntil = Duration.zero;

  bool _started = false;
  bool _paused = false;
  bool _disposed = false;
  QcfPackStats? _stats;
  int _statsRevision = -1;

  /// Whether every page font is on the phone.
  bool get isComplete => _queue.isEmpty;

  /// The pages that still have to be fetched.
  Set<int> get _queue {
    var queue = _remaining;
    if (queue == null) {
      queue = <int>{
        for (var page = 1; page <= kQcfPageCount; page++)
          if (!store.hasPage(page)) page,
      };
      _remaining = queue;
    }
    return queue;
  }

  /// Starts (or resumes) the sweep. Idempotent.
  void start() {
    if (_disposed) return;
    _paused = false;
    paused.value = false;
    if (_queue.isEmpty) {
      running.value = false;
      return;
    }
    running.value = true;
    if (!_started) {
      _started = true;
      scheduleMicrotask(_pump);
      return;
    }
    _pump();
  }

  /// Holds the sweep where it is; [start] carries on from the same page.
  ///
  /// The page on screen is **not** affected: a font the reader needs is fetched
  /// by `fetchNow`, outside this queue, so holding the sweep never leaves a
  /// member staring at a page that will not load.
  void pause() {
    if (_disposed || _paused) return;
    _paused = true;
    _timer?.cancel();
    _timer = null;
    paused.value = true;
  }

  /// Stops the sweep and takes its notification down. What landed stays.
  ///
  /// [start] takes it up again, and works out what is still missing from the
  /// disk — which is why a cancel costs nothing but the pages not yet fetched.
  void cancel() {
    if (_disposed) return;
    _paused = true;
    _timer?.cancel();
    _timer = null;
    paused.value = false;
    running.value = false;
    _remaining = null;
    _started = false;
  }

  /// Asks for [pages] to be fetched, soonest first, in [priority] order.
  void hint(Iterable<int> pages, {required int priority}) {
    var order = 0;
    for (final page in pages) {
      final score = priority * 1000000 + order.clamp(0, 999999);
      _scoreFor(page.clamp(1, kQcfPageCount), score);
      order++;
    }
    if (!_disposed && !_paused) start();
  }

  /// Asks for one page now — the page on screen.
  void request(int page) => hint(<int>[page], priority: priorityCurrent);

  /// Installs one page **now** and waits for it.
  ///
  /// An action that cannot continue without the font — sharing the page, or the
  /// first render of the wird — awaits this instead of queueing.
  Future<QcfChunkResult> fetchNow(int page) async {
    final wanted = page.clamp(1, kQcfPageCount);
    final result = await store.install(wanted);
    if (result.isSaved) {
      _failures.remove(wanted);
      _queue.remove(wanted);
      _bump();
    } else {
      _failures[wanted] = result.failure ?? QcfChunkFailure.offline;
    }
    return result;
  }

  /// Why [page] could not be fetched, or null when nothing failed.
  QcfChunkFailure? failureFor(int page) => _failures[page];

  /// How many fonts are stored and how much disk they take, cached until the
  /// next chunk lands.
  QcfPackStats get stats {
    final cached = _stats;
    if (cached != null && _statsRevision == revision.value) return cached;
    final fresh = store.stats();
    _stats = fresh;
    _statsRevision = revision.value;
    return fresh;
  }

  /// Stops the sweep and drops its timer. The HTTP client belongs to the
  /// process and is deliberately not closed here.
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
    if (_disposed || _paused) return;
    if (_queue.isEmpty) {
      running.value = false;
      _timer?.cancel();
      _timer = null;
      return;
    }
    final now = _clock.elapsed;
    while (_inFlight.length < maxConcurrent) {
      final page = _next(now);
      if (page == null) break;
      _launch(page);
    }
    _arm(now);
  }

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
      store.install(page).then((result) {
        _inFlight.remove(page);
        if (result.isSaved) {
          _failures.remove(page);
          _queue.remove(page);
          _penalty = initialPenalty;
          _bump();
        } else {
          _failures[page] = result.failure ?? QcfChunkFailure.offline;
          _blockedUntil = _clock.elapsed + _penalty + _jitter();
          if (_penalty < maxPenalty) _penalty = _penalty * 2;
        }
        _pump();
      }),
    );
  }

  void _arm(Duration now) {
    _timer?.cancel();
    _timer = null;
    if (_inFlight.isNotEmpty) return;
    if (now < _blockedUntil) {
      final wait = _blockedUntil - now;
      _timer = Timer(wait + const Duration(milliseconds: 20), _pump);
    }
  }

  /// A little jitter, so a fleet that lost the same network never retries in
  /// lockstep.
  static Duration _jitter() => Duration(milliseconds: Random().nextInt(500));

  void _bump() {
    revision.value++;
    _stats = null;
    if (_queue.isEmpty) {
      running.value = false;
      paused.value = false;
    }
  }
}
