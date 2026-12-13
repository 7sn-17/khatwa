/// Whether today's wird has been read through, as the reader sees it.
///
/// The rule is a **position**, never a page turn count: the reader is fed every
/// page it puts on screen, and [isComplete] is true when every page of the wird
/// has been one of them. A set means reading back and forth cannot count a page
/// twice, and nothing is claimed by arriving somewhere — a jump to page 600 is
/// not reading a ten-page wird.
///
/// **The completion card is due only when the member turns the page *past* the
/// wird** — `saw(lastPage + 1)` — never by landing on the last page itself
/// (owner, 2026-12-13). Landing on page 10 of a 6–10 wird means the member is
/// *reading* page 10, and raising «أنهيت وردك» over it rushes them; the card
/// belongs to the moment they try to go on, which is when the wird is really
/// behind them. While they sit on the last page the ordinary «أنهيت وردي»
/// button is the way to finish it.
///
/// It is **seeded** with everything at or below the page the reader opened on,
/// because that is the position the app already treats as read: a wird read
/// across two openings (closed after page seven, resumed at page eight) still
/// completes, and so does one the member had already read past before opening
/// the reader again.
class WirdReading {
  /// Creates a tracker for a wird of [pages], opened at [openedAt].
  WirdReading({required this.pages, required int openedAt})
    : _seen = <int>{
        for (final page in pages)
          if (page <= openedAt) page,
      },
      // Opening **past** the wird is the same fact as having turned past it;
      // opening *on* its last page is not, which is the point of the rule.
      _passedEnd = pages.isNotEmpty && openedAt > _lastPageOf(pages);

  /// The pages of the wird this reading belongs to.
  final List<int> pages;

  final Set<int> _seen;

  /// Whether the member has gone beyond the wird's last page.
  bool _passedEnd;

  /// The wird's own last page, or 0 when there is no wird.
  int get lastPage => _lastPageOf(pages);

  /// How many of the wird's pages have been on screen.
  int get seen => _seen.length;

  /// Whether every page of the wird has been shown (and the wird is not empty).
  bool get isComplete => pages.isNotEmpty && _seen.length >= pages.length;

  /// Whether the member turned the page **past** the wird's last page.
  ///
  /// This is the fact the completion card hangs on — not [isComplete]: reaching
  /// the last page is arriving, and going one page further is finishing.
  bool get passedTheEnd => _passedEnd;

  /// Whether the congratulation card is due.
  ///
  /// One getter so the reader cannot drift: the card is due exactly when the
  /// wird is behind the member ([passedTheEnd]) and there is a wird at all.
  /// An empty tracker (a plain open, not a wird) is never due.
  bool get completionDue => pages.isNotEmpty && _passedEnd;

  /// Records that [page] was put on screen. A page outside the wird — or one
  /// already counted — changes nothing, except that the page immediately after
  /// the wird's last page marks the wird as passed.
  void saw(int page) {
    if (pages.contains(page)) {
      _seen.add(page);
      return;
    }
    if (pages.isNotEmpty && page == lastPage + 1) _passedEnd = true;
  }

  static int _lastPageOf(List<int> pages) =>
      pages.isEmpty ? 0 : pages.reduce((a, b) => a > b ? a : b);
}
