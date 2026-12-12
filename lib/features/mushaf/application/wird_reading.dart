/// Whether today's wird has been read through, as the reader sees it.
///
/// The rule is a **position**, never a page turn count: the reader is fed every
/// page it puts on screen, and the wird is complete when every page of it has
/// been one of them. A set means reading back and forth cannot count a page
/// twice, and nothing is claimed by arriving somewhere — a jump to page 600 is
/// not reading a ten-page wird.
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
      };

  /// The pages of the wird this reading belongs to.
  final List<int> pages;

  final Set<int> _seen;

  /// How many of the wird's pages have been on screen.
  int get seen => _seen.length;

  /// Whether every page of the wird has been shown (and the wird is not empty).
  bool get isComplete => pages.isNotEmpty && _seen.length >= pages.length;

  /// Records that [page] was put on screen. A page outside the wird — or one
  /// already counted — changes nothing.
  void saw(int page) {
    if (pages.contains(page)) _seen.add(page);
  }
}
