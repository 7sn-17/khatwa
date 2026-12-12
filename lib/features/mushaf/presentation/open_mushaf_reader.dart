import 'package:khatwa/features/mushaf/presentation/mushaf_reader_screen.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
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
Future<void> openMushafReader(
  BuildContext context, {
  required int initialPage,
  List<int> wirdPages = const <int>[],
  Future<void> Function()? onFinishWird,
  String? assignmentId,
  String? groupId,
}) {
  return Navigator.of(context).push(
    KhatwaSubRoute<void>(
      builder: (_) => MushafReaderScreen(
        initialPage: initialPage,
        wirdPages: wirdPages,
        onFinishWird: onFinishWird,
        assignmentId: assignmentId,
        groupId: groupId,
      ),
    ),
  );
}
