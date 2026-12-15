import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/time/clock_label.dart';
import 'package:khatwa/data/models/member_profile_summary.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/ui/widgets/design/khatwa_group_avatar.dart';
import 'package:khatwa/ui/widgets/member_profile_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// The sheet's shared-group chips: they name groups the two members have in
/// common, and a tap hands the caller the id to re-scope to. Nothing about
/// which groups are shared is decided here — that is the server's answer.
void main() {
  MemberProfileSummary summary({
    bool isSelf = false,
    bool canNudge = false,
    bool canReport = false,
    List<Map<String, Object?>> shared = const <Map<String, Object?>>[],
  }) => MemberProfileSummary.fromJson(<String, Object?>{
    'user_id': 'u1',
    'display_name': 'هو',
    'avatar_url': null,
    'is_self': isSelf,
    'group_id': 'g1',
    'in_group': true,
    'role': 'member',
    'joined_at': null,
    'personal_streak': 3,
    'group_streak': 5,
    'points_total': 12,
    'pages_total': 30,
    'khatmahs_done': 0,
    'week': const <Map<String, Object?>>[],
    'capabilities': <String, Object?>{
      'is_self': isSelf,
      'can_nudge': canNudge,
      'can_report': canReport,
    },
    'shared_groups': shared,
  });

  /// A real phone's surface: the harness default of 800×600 scales every `.sp`
  /// in the sheet differently from the device, and it sits low enough to push
  /// the chips off the bottom of the screen.
  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget child) => ScreenUtilInit(
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
    builder: (context, _) => MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<Object>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: child),
    ),
  );

  const key = (userId: 'u1', groupId: 'g1');

  testWidgets('a shared group chip hands back its own id', (tester) async {
    phone(tester);
    String? picked;
    final data = summary(
      shared: const <Map<String, Object?>>[
        {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
        {'id': 'g3', 'name': 'مجموعة ثالثة', 'member_count': 7},
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileProvider(key).overrideWith((ref) async => data),
        ],
        child: app(
          MemberProfileSheet(
            userId: 'u1',
            groupId: 'g1',
            onSelectGroup: (id) => picked = id,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('مجموعة ثانية'), findsOneWidget);

    await tester.tap(find.text('مجموعة ثالثة'));
    await tester.pumpAndSettle();

    expect(picked, 'g3');
  });

  testWidgets('no chips are drawn about oneself', (tester) async {
    phone(tester);
    final data = summary(
      isSelf: true,
      shared: const <Map<String, Object?>>[
        {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileProvider(key).overrideWith((ref) async => data),
        ],
        child: app(const MemberProfileSheet(userId: 'u1', groupId: 'g1')),
      ),
    );
    await tester.pumpAndSettle();

    // One's own groups are not "shared with" anyone.
    expect(find.text('مجموعة ثانية'), findsNothing);
  });

  testWidgets('picking another shared group re-reads the sheet for it', (
    tester,
  ) async {
    phone(tester);
    final reads = <String>[];
    final fromG1 = summary(
      shared: const <Map<String, Object?>>[
        {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
      ],
    );
    final fromG2 = summary();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileProvider(key).overrideWith((ref) async {
            reads.add('g1');
            return fromG1;
          }),
          memberProfileProvider((userId: 'u1', groupId: 'g2'))
              .overrideWith((ref) async {
                reads.add('g2');
                return fromG2;
              }),
        ],
        child: app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showMemberProfileSheet(context, userId: 'u1', groupId: 'g1'),
              child: const Text('افتح'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();
    expect(reads, <String>['g1']);

    await tester.tap(find.text('مجموعة ثانية'));
    await tester.pumpAndSettle();

    // The sheet closed and re-opened on the picked group, and asked the server
    // for **that** group's answer: one group's facts never answer another's.
    expect(reads, <String>['g1', 'g2']);
    expect(find.byType(MemberProfileSheet), findsOneWidget);
  });

  testWidgets('a member of only one group sees no selector', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileProvider(key).overrideWith((ref) async => summary()),
        ],
        child: app(const MemberProfileSheet(userId: 'u1', groupId: 'g1')),
      ),
    );
    await tester.pumpAndSettle();

    // No chips: there is no other group to offer, and an empty row is not
    // drawn at all.
    expect(find.byType(KhatwaGroupAvatar), findsNothing);
  });

  testWidgets('the roster hands over today, and the card shows it', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileProvider(key).overrideWith(
            (ref) async => summary(canNudge: true, canReport: true),
          ),
        ],
        child: app(
          MemberProfileSheet(
            userId: 'u1',
            groupId: 'g1',
            // The controls draw only when the caller offers them, exactly as
            // the roster does.
            onEncourage: (_) async => true,
            onReport: (_) async {},
            extras: const MemberProfileExtras(
              wirdDone: true,
              bidPages: 7,
              bidFinished: true,
              pagesToday: 4,
              finishedAt: '17:45',
              // The caller's own nudge is spent, so the control is the
              // server's «شجّعته اليوم» and not a second invitation.
              encourage: EncourageOffer.settled,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileSheet)),
    );
    expect(find.text(l10n.today), findsOneWidget);
    expect(find.text(l10n.wirdDoneStatus), findsOneWidget);
    expect(find.text(l10n.bidDoneToday(7)), findsOneWidget);
    expect(find.text(l10n.pagesTodayLabel), findsOneWidget);
    // 17:45 is the shape that is stored; the member reads a 12-hour clock.
    expect(find.text(finishedAtText('17:45', l10n)), findsOneWidget);
    expect(find.text(l10n.encouragedTodayLabel), findsOneWidget);
    expect(find.text(l10n.report), findsOneWidget);
  });

  testWidgets('an off control says why, and the board place is shown', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileProvider(key)
              .overrideWith((ref) async => summary(canNudge: true)),
        ],
        child: app(
          MemberProfileSheet(
            userId: 'u1',
            groupId: 'g1',
            onEncourage: (_) async => true,
            extras: const MemberProfileExtras(
              place: 7,
              encourage: EncourageOffer.off,
              encourageOffDetail: 'أوقف المشرف التشجيع في «مجموعة ثانية»',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileSheet)),
    );
    expect(find.text(l10n.ranking), findsOneWidget);
    expect(find.text('7'), findsOneWidget);

    // The control stays — visibly off — and tapping it explains why, rather
    // than disappearing and leaving the member to wonder.
    await tester.ensureVisible(find.text(l10n.encourageOffInGroup));
    await tester.pump();
    await tester.tap(find.text(l10n.encourageOffInGroup));
    // Two bounded pumps: the toast's own entrance, without `pumpAndSettle`
    // running the clock far enough to hide it again.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('أوقف المشرف التشجيع في «مجموعة ثانية»'), findsOneWidget);
  });

  testWidgets('the sheet lays out at a 1.3× font without overflowing', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileProvider(key).overrideWith(
            (ref) async => summary(
              canNudge: true,
              canReport: true,
              shared: const <Map<String, Object?>>[
                {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
              ],
            ),
          ),
        ],
        child: app(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: MemberProfileSheet(
              userId: 'u1',
              groupId: 'g1',
              onEncourage: (_) async => true,
              onReport: (_) async {},
              extras: const MemberProfileExtras(
                wirdDone: false,
                pagesToday: 0,
                place: 12,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // A yellow striped overflow is an exception, not a visual detail.
    expect(tester.takeException(), isNull);
  });
}
