import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:material_ui/material_ui.dart';

/// The label the wird card puts under the page range.
///
/// It is the app's own words for "is this the day's portion, a debt, or pages
/// read ahead", and it is what called a member «متقدم» after the admin rewound
/// the start page: the range was 22→26 while the group's due portion was 20→24.
/// The server now keeps those two in step (batch 13), and this pins the client
/// side of the same rule — the ordinary day must never be dressed up as
/// "ahead".
TodayWirdView _view({
  required int from,
  required int to,
  int? dueStart,
  int? dueEnd,
  int groupPage = 19,
}) => TodayWirdView(
  group: UiGroup(
    id: 'g1',
    name: 'قرآن',
    memberCount: 4,
    pagesPerDay: 5,
    privacy: GroupPrivacy.privateByCode,
    iconName: 'book-open',
    color: const Color(0xFF12685A),
    currentPage: groupPage,
  ),
  fromPage: from,
  toPage: to,
  surahName: 'الكهف',
  personalStreak: 2,
  groupStreak: 3,
  finished: false,
  weekDays: const <bool>[false, false, false, false, false, false, true],
  weekStates: const <WeekDayState>[
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.today,
  ],
  notFinished: const <UiMember>[],
  bidders: const <UiBidder>[],
  dueStartPage: dueStart,
  dueEndPage: dueEnd,
);

void main() {
  test('the day the group is on is the ordinary portion', () {
    final view = _view(from: 20, to: 24, dueStart: 20, dueEnd: 24);
    expect(view.portion, WirdPortion.today);
  });

  test('a rewound start is the ordinary portion, never «ahead»', () {
    // The exact shape batch 13 asserts the server now produces after an admin
    // moved the start from 22 to 20.
    final view = _view(from: 20, to: 24, dueStart: 20, dueEnd: 24);
    expect(view.portion, isNot(WirdPortion.ahead));
    expect(view.portion, WirdPortion.today);
  });

  test('the broken shape really did read as «ahead»', () {
    // The pre-fix data: a pointer left at 21 while the group went to 19. The
    // label was not wrong about the numbers; the numbers were wrong.
    final view = _view(from: 22, to: 26, dueStart: 20, dueEnd: 24);
    expect(view.portion, WirdPortion.ahead);
  });

  test('a member behind the group carries a backlog', () {
    final view = _view(from: 14, to: 24, dueStart: 20, dueEnd: 24);
    expect(view.portion, WirdPortion.backlog);
  });

  test('a member who really read past the portion is «ahead»', () {
    // 27 pages where the day's portion ends at 24: honest, and it must stay
    // sayable — the fix must not silence a true «متقدم».
    final view = _view(from: 27, to: 31, dueStart: 20, dueEnd: 24);
    expect(view.portion, WirdPortion.ahead);
  });

  test('an assignment the server did not describe carries no label', () {
    final view = _view(from: 20, to: 24);
    expect(view.portion, isNull);
  });

  test('the page range is the assignment, and a bid extends its end', () {
    final view = _view(from: 20, to: 24, dueStart: 20, dueEnd: 24);
    expect(view.pageCount, 5);
    expect(view.endPage, 24);
  });
}
