/// Whether today's wird has been read through, as the reader sees it.
///
/// The rule is a **sequential read**, never a page-turn count and never a
/// position: the reader is fed every page it puts on screen, and a page counts
/// only when it is the one after the page already read. [isComplete] is true
/// when the run has covered every page of the wird.
///
/// **Skipped pages do not count.** A jump inside the wird reads nothing, so it
/// cannot make [isComplete] true. But **reaching any page beyond the portion**
/// (the next page or a deliberate jump past it) is the moment the member has
/// gone past today's wird: that sets [passedTheEnd] and raises the completion
/// card ([completionDue]) — «إنهاء الورد» or «مزايدة» — even if the run was not
/// read in full. The card's copy distinguishes the two cases.
///
/// **A resume is kept, but only inside the wird.** A device-local resume hint
/// seeds the run from the server's start through that page; opening outside
/// the wird seeds nothing, and the reader opens at the wird's own start. The
/// card is due when the member turns **past** the wird's last page, never by
/// landing on the last page itself (owner, 2026-12-13).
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

  /// Whether the completion card is due: the member has gone past the
  /// portion's last page. One getter so the reader cannot drift; [isComplete]
  /// says whether it was read in full (the card chooses its copy from that).
  bool get completionDue => pages.isNotEmpty && _passedEnd;

  /// The page the run has reached, or null before it starts.
  int? get reachedPage => _lastShown;

  /// Records that [page] was put on screen.
  ///
  /// Any page beyond the portion sets [passedTheEnd] — that is the member
  /// crossing the allotted portion, wherever they landed. Inside the portion
  /// only the next page after the run is credited; a jump or a re-read reads
  /// nothing new.
  void saw(int page) {
    if (pages.isEmpty) return;
    if (page > lastPage) {
      _passedEnd = true;
      return;
    }
    if (_lastShown == null) {
      if (page == firstPage) {
        _lastShown = page;
        _seen.add(page);
        _advanced = true;
      }
      return;
    }
    final next = _lastShown! + 1;
    if (page == next && page <= lastPage) {
      _lastShown = page;
      _seen.add(page);
      _advanced = true;
    }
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
