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
/// **The completion card is due only when the member turns the page *past* the
/// wird** — and only after the whole wird has been read (`saw(lastPage + 1)` on
/// a complete run) — never by landing on the last page itself (owner,
/// 2026-12-13). While they sit on the last page, the ordinary «أنهيت وردي»
/// button is the way to finish it.
///
/// **Resuming is kept, but only inside the wird.** Opening the reader on a page
/// *within* the wird seeds the run up to it (a wird read across two openings —
/// closed after page seven, resumed at page eight — still completes). Opening
/// outside it seeds nothing: the saved position is account-wide and freely
/// movable, so it is not evidence of reading *this* wird. The reader therefore
/// opens a wird session at the wird's own start whenever the saved page is
/// outside it, and the seed can never be the shortcut it used to be.
class WirdReading {
  /// Creates a tracker for a wird of [pages], opened at [openedAt].
  factory WirdReading({required List<int> pages, required int openedAt}) {
    final seed = _seed(pages, openedAt);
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

  /// Whether the reader moved off the run — set until the reader shows the
  /// gentle notice, then cleared.
  bool _jumped = false;

  /// Whether the member has gone beyond the wird's last page.
  bool _passedEnd = false;

  /// The wird's own first page, or 0 when there is no wird.
  int get firstPage =>
      pages.isEmpty ? 0 : pages.reduce((a, b) => a < b ? a : b);

  /// The wird's own last page, or 0 when there is no wird.
  int get lastPage => pages.isEmpty ? 0 : pages.reduce((a, b) => a > b ? a : b);

  /// How many of the wird's pages have been read in order.
  int get seen => _seen.length;

  /// Whether every page of the wird has been read (and the wird is not empty).
  bool get isComplete => pages.isNotEmpty && _seen.length >= pages.length;

  /// Whether the member turned the page **past** the wird's last page.
  bool get passedTheEnd => _passedEnd;

  /// Whether the congratulation card is due: the wird is fully read *and* the
  /// member turned past it. One getter so the reader cannot drift.
  bool get completionDue => pages.isNotEmpty && isComplete && _passedEnd;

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
      } else if (page > firstPage) {
        _jumped = true;
      }
      return;
    }
    final next = _lastShown! + 1;
    if (page == next && page <= lastPage) {
      _lastShown = page;
      _seen.add(page);
      return;
    }
    if (page == lastPage + 1) {
      // Turning past the end counts only once the wird is really read; doing it
      // early is a skip, and the reader says so.
      if (isComplete) {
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

  /// The contiguous run up to [openedAt], and only while [openedAt] is inside
  /// the wird. Empty for an open outside it.
  static Iterable<int> _seed(List<int> pages, int openedAt) {
    if (pages.isEmpty) return const <int>[];
    final first = pages.reduce((a, b) => a < b ? a : b);
    final last = pages.reduce((a, b) => a > b ? a : b);
    if (openedAt < first || openedAt > last) return const <int>[];
    return <int>[
      for (final page in pages)
        if (page >= first && page <= openedAt) page,
    ];
  }
}
