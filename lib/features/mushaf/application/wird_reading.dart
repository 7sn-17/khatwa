/// Whether today's wird has been read through, as the reader sees it.
///
/// The rule is a **sequential read**, never a page-turn count and never a
/// position: the reader is fed every page it puts on screen, and a page counts
/// only when it is the one after the page already read. [isComplete] is true
/// when the run has covered every page of the wird.
///
/// **A jump is not reading.** Jumping straight to page 200 cannot complete a
/// 16–20 wird, and it cannot raise the card either: the run did not pass
/// through 16–20, and turning past the end only counts once the wird is
/// complete. The reader is told (`jumpDetected`) so it can say so gently
/// instead of congratulating (owner's report, 2026-12-15).
///
/// **A resume is not reading either.** The run's origin comes from the
/// **server** (`wirdStart`, which is the assignment's recorded `start_pointer`
/// plus one) — so a new device knows exactly where the wird begins, and the fix
/// does not depend on anything this phone remembers. This device may also hold
/// its own high-water mark for the run (`resumeHint`); that is a **hint** that
/// lets a genuine resume continue where it stopped, and it can never do more
/// than that: it is ignored outside the wird, and a run that was only *seeded*
/// cannot raise the card at all ([completionDue] additionally requires this
/// session to have advanced the run). Owner's ruling, 2026-12-15, after the
/// premature-completion report.
///
/// **The completion card is due only when the member turns the page *past* the
/// wird** — and only after the whole wird has really been read (`saw(lastPage +
/// 1)` on a complete, *advanced* run) — never by landing on the last page
/// itself (owner, 2026-12-13). While they sit on the last page, the ordinary
/// «أنهيت وردي» button is the way to finish it.
class WirdReading {
  /// Creates a tracker for a wird of [pages].
  ///
  /// [wirdStart] is the wird's own first page **as the server recorded it**
  /// (`daily_assignments.start_pointer + 1`, or `start_page`); a hint below it
  /// is not evidence of reading this wird. `resumeHint` is this device's own
  /// high-water mark for the run, or null when there is none (a new device).
  factory WirdReading({
    required List<int> pages,
    required int wirdStart,
    int? resumeHint,
  }) {
    final seed = _seed(pages, wirdStart, resumeHint);
    return WirdReading._(pages, seed);
  }

  WirdReading._(this.pages, Iterable<int> seed)
    : _seen = seed.toSet(),
      _lastShown = seed.isEmpty ? null : seed.reduce((a, b) => a > b ? a : b);

  /// The pages of the wird this reading belongs to.
  final List<int> pages;

  final Set<int> _seen;

  /// The last page of the run that has really been read, or null before the run
  /// starts.
  int? _lastShown;

  /// Whether the run moved off itself — set until the reader shows the gentle
  /// notice, then cleared.
  bool _jumped = false;

  /// Whether the member has gone beyond the wird's last page.
  bool _passedEnd = false;

  /// Whether **this session** read at least one page of the run.
  ///
  /// A resume continues a run; it does not complete one. Without this, a phone
  /// that merely remembered a high-water mark could raise the card for a wird
  /// nobody read — the premature-completion report.
  bool _advanced = false;

  /// The wird's own first page, or 0 when there is no wird.
  int get firstPage =>
      pages.isEmpty ? 0 : pages.reduce((a, b) => a < b ? a : b);

  /// The wird's own last page, or 0 when there is no wird.
  int get lastPage => pages.isEmpty ? 0 : pages.reduce((a, b) => a > b ? a : b);

  /// How many of the wird's pages have been read in order.
  int get seen => _seen.length;

  /// Whether every page of the wird has been covered (and the wird is not
  /// empty). Coverage alone is not a completion: see [completionDue].
  bool get isComplete => pages.isNotEmpty && _seen.length >= pages.length;

  /// Whether this session read anything of the run.
  bool get advanced => _advanced;

  /// Whether the member turned the page **past** the wird's last page.
  bool get passedTheEnd => _passedEnd;

  /// Whether the congratulation card is due: the wird is fully read, **this
  /// session advanced it**, and the member turned past it. One getter so the
  /// reader cannot drift.
  bool get completionDue =>
      pages.isNotEmpty && isComplete && _passedEnd && _advanced;

  /// The page the run has reached, or null before it starts.
  int? get reachedPage => _lastShown;

  /// Whether a jump happened since the last [takeJumpNotice].
  bool get jumpDetected => _jumped;

  /// Reads and clears the jump flag, so the notice is shown once per jump.
  bool takeJumpNotice() {
    final had = _jumped;
    _jumped = false;
    return had;
  }

  /// Records that [page] was put on screen. Only the page after the run counts;
  /// a forward jump marks the reading as jumped and counts nothing.
  void saw(int page) {
    if (pages.isEmpty) return;
    if (_lastShown == null) {
      if (page == firstPage) {
        _lastShown = page;
        _seen.add(page);
        _advanced = true;
      } else if (page > firstPage) {
        _jumped = true;
      }
      return;
    }
    final next = _lastShown! + 1;
    if (page == next && page <= lastPage) {
      _lastShown = page;
      _seen.add(page);
      _advanced = true;
      return;
    }
    if (page == lastPage + 1) {
      // Turning past the end counts only once the run is really complete **and
      // this session read part of it**; a seeded run doing it is a skip, and
      // the reader says so rather than congratulating.
      if (isComplete && _advanced) {
        _passedEnd = true;
      } else {
        _jumped = true;
      }
      return;
    }
    // Anything else — a leap forward, a leap to another place, a page already
    // behind the run — reads nothing. Only a forward leap is worth telling the
    // member about; re-reading an earlier page is ordinary.
    if (page > next) _jumped = true;
  }

  /// The pages a **recorded resume** can justify: from the wird's own start
  /// through [hint], and only inside the wird.
  ///
  /// [wirdStart] is the server's own floor, so a hint that falls below it (or a
  /// hint from another day, or from another group's wird) seeds nothing. A null
  /// [hint] is a device that has never read this wird: the run starts at the
  /// wird's first page, which is the honest answer.
  static Iterable<int> _seed(List<int> pages, int wirdStart, int? hint) {
    if (pages.isEmpty || hint == null) return const <int>[];
    final first = pages.reduce((a, b) => a < b ? a : b);
    final last = pages.reduce((a, b) => a > b ? a : b);
    if (hint < wirdStart || hint < first || hint > last) {
      return const <int>[];
    }
    return <int>[
      for (final page in pages)
        if (page >= first && page <= hint) page,
    ];
  }
}
