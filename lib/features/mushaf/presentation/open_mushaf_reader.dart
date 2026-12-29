import 'package:khatwa/features/mushaf/presentation/mushaf_reader_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the one Quran reader — the only way in.
///
/// Every entry point goes through this function, so a page behaves the same
/// wherever it was opened from (اقرأ الآن, a bid's extra pages, the Mushaf tab,
/// a notification that names a page): same reader, same gestures, same cache,
/// same reading direction. Nothing is ever negotiated first — no dialog, no
/// download prompt, no progress bar; a page that is not on the phone yet starts
/// downloading at top priority and appears as soon as it lands.
///
/// [wirdPages] is the set of pages the opening belongs to, in order, and is
/// what the sweep fetches right after the page on screen. [onFinishWird] is the
/// wird flow's own finish action: it is offered in the overlay once the last
/// wird page is reached, and only when both are given. Opening pages outside a
/// wird (the Mushaf tab) passes neither, so nothing is ever offered there.
///
/// [assignmentId] and [groupId] are today's assignment, when the opening
/// belongs to a wird. They are what makes the reader the same reading as
/// اليوم: the wird is watched through the group (finished on either screen,
/// both know at once), and a mazayada session is held against the assignment —
/// one session, one state, whichever side started it.
///
/// [resumeFromSaved] is the rule for plain reading: true (a mazayada session,
/// the tab's continue card) means the member's own last page, and [initialPage]
/// is only the fallback for someone who has never turned a page. False is for
/// a caller that means one exact page (the tab's surah/juz/search entries).
/// A wird session ([wirdPages] non-empty) always opens on the caller's server
/// page, never on the account-wide saved position.
Future<void> openMushafReader(
  BuildContext context, {
  required int initialPage,
  List<int> wirdPages = const <int>[],
  int? wirdStart,
  Future<void> Function()? onFinishWird,
  String? assignmentId,
  String? groupId,
  bool resumeFromSaved = true,
  String? highlightLocation,
}) {
  return Navigator.of(context).push(
    _MushafReaderRoute<void>(
      builder: (_) => MushafReaderScreen(
        initialPage: initialPage,
        wirdPages: wirdPages,
        wirdStart: wirdStart,
        onFinishWird: onFinishWird,
        assignmentId: assignmentId,
        groupId: groupId,
        resumeFromSaved: resumeFromSaved,
        highlightLocation: highlightLocation,
      ),
    ),
  );
}

/// A light, quick reader entrance: a short fade with a tiny rise, no scale
/// layer and no 380ms wait — the page should feel like it opens under the
/// hand, not play an animation while the reader assembles.
class _MushafReaderRoute<T> extends PageRouteBuilder<T> {
  _MushafReaderRoute({required WidgetBuilder builder})
    : super(
        pageBuilder: (context, animation, _) => builder(context),
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.018),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      );
}
