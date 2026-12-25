import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/referral_stats.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/referral_provider.dart';
import 'package:khatwa/ui/widgets/redeem_invite_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// «تفعيل كود الدعوة» (owner, 2026-12-13).
///
/// The modal is the only redeem surface in the app, so these are the rules that
/// matter: what the field accepts, that one tap sends one request, that a
/// refusal keeps what was typed, and that a success is the app's own
/// celebration — in light and in dark.

/// A stand-in for the network: it answers whatever the test needs and counts
/// how many times it was asked.
class _FakeEntry extends ReferralEntry {
  _FakeEntry(this._answer);

  final Future<ReferralEntryResult> Function(String code) _answer;

  /// Every code that reached the "server".
  final List<String> calls = <String>[];

  @override
  Future<ReferralEntryResult> enter(String rawCode) {
    calls.add(rawCode);
    return _answer(rawCode);
  }
}

void main() {
  late _FakeEntry entry;

  Widget app({
    required ThemeData theme,
    TextScaler textScaler = TextScaler.noScaling,
    bool showOwnCode = true,
  }) {
    final container = ProviderContainer(
      overrides: [
        referralEntryProvider.overrideWith(() => entry),
        // The member's own facts: the modal reads them for its «كودك» face, and
        // the real provider would go to the network.
        referralStatsProvider.overrideWith(
          (ref) async => const ReferralStats(
            code: 'HASA',
            joined: 2,
            confirmed: 1,
            pointsEach: 5,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return UncontrolledProviderScope(
      container: container,
      // `KhatwaButton` scales through `ScreenUtil`, so the window it sits in
      // needs the wrapper; without it the button throws in a test.
      child: ScreenUtilInit(
        designSize: const Size(392.73, 800.73),
        splitScreenMode: true,
        builder: (context, _) => MaterialApp(
          theme: theme,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: textScaler),
            child: child!,
          ),
          home: _Opener(showOwnCode: showOwnCode),
        ),
      ),
    );
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      // The Scaffold is *inside* the MaterialApp's Localizations (its own
      // element sits above them), so it is what can resolve a string.
      AppLocalizations.of(tester.element(find.byType(Scaffold).first));

  setUp(() {
    entry = _FakeEntry(
      (_) async =>
          (status: ReferralEntryStatus.invalid, inviterName: '', points: 0),
    );
  });

  testWidgets(
    'the field uppercases what is typed and keeps letters and digits',
    (tester) async {
      await tester.pumpWidget(app(theme: AppTheme.light));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('redeemInviteField')),
        'ab c1-2',
      );
      await tester.pump();

      final field = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('redeemInviteField')),
      );
      expect(field.controller!.text, 'ABC1');
    },
  );

  testWidgets('a double tap on «تفعيل» sends one request, not two', (
    tester,
  ) async {
    // The first attempt is held open, exactly like a slow network: the second
    // tap arrives while the first is still in flight.
    final gate = Completer<ReferralEntryResult>();
    entry = _FakeEntry((_) => gate.future);

    await tester.pumpWidget(app(theme: AppTheme.light));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('redeemInviteField')),
      'ABC123',
    );
    await tester.pump();

    final activate = find.byKey(const ValueKey<String>('redeemInviteAction'));
    await tester.tap(activate);
    await tester.tap(activate);
    await tester.pump();

    expect(entry.calls, hasLength(1));

    gate.complete((
      status: ReferralEntryStatus.invalid,
      inviterName: '',
      points: 0,
    ));
    await tester.pumpAndSettle();
  });

  testWidgets('a refusal states one sentence and keeps what was typed', (
    tester,
  ) async {
    await tester.pumpWidget(app(theme: AppTheme.light));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('redeemInviteField')),
      'ABC123',
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('redeemInviteAction')));
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(find.text(l10n.referralErrorInvalid), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('redeemInviteField')),
    );
    expect(field.controller!.text, 'ABC1');
    // Still open: a typo is one edit away, not a re-open.
    expect(
      find.byKey(const ValueKey<String>('redeemInviteAction')),
      findsOneWidget,
    );
  });

  testWidgets('a linked code becomes the celebration, and «تم» closes it', (
    tester,
  ) async {
    entry = _FakeEntry(
      (_) async =>
          (status: ReferralEntryStatus.linked, inviterName: 'أ', points: 5),
    );
    await tester.pumpWidget(app(theme: AppTheme.light));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('redeemInviteField')),
      'ABC123',
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('redeemInviteAction')));
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(find.text(l10n.referralSuccessTitle), findsOneWidget);
    expect(find.text(l10n.referralSuccessBody(5)), findsOneWidget);
    expect(find.text(l10n.done), findsOneWidget);

    await tester.tap(find.text(l10n.done));
    await tester.pumpAndSettle();
    expect(find.text(l10n.referralSuccessTitle), findsNothing);
  });

  testWidgets("«اعرض كودك» turns the modal into the member's own code", (
    tester,
  ) async {
    await tester.pumpWidget(app(theme: AppTheme.light));
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);

    await tester.tap(find.text(l10n.redeemInviteShowMine));
    await tester.pumpAndSettle();

    // The code becomes the surface, with both things to do with it — and the
    // field is gone, because there is nothing to type here.
    expect(find.text('HASA'), findsOneWidget);
    expect(find.text(l10n.referralCopyCode), findsOneWidget);
    expect(find.text(l10n.referralShareInvite), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('redeemInviteField')),
      findsNothing,
    );

    // And back to entering a friend's code.
    await tester.tap(find.text(l10n.redeemInviteEnterCode));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('redeemInviteField')),
      findsOneWidget,
    );
  });

  testWidgets('the own-code link can be hidden for the first-run prompt', (
    tester,
  ) async {
    await tester.pumpWidget(app(theme: AppTheme.light, showOwnCode: false));
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.redeemInviteShowMine), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('redeemInviteField')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('redeemInviteAction')),
      findsOneWidget,
    );
  });

  testWidgets('it draws in dark mode on a small screen without overflowing', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(theme: AppTheme.dark));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('redeemInviteAction')),
      findsOneWidget,
    );
  });
}

/// A screen with one button that opens the modal — the real entry point.
class _Opener extends StatefulWidget {
  const _Opener({this.showOwnCode = true});

  final bool showOwnCode;

  @override
  State<_Opener> createState() => _OpenerState();
}

class _OpenerState extends State<_Opener> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    await showRedeemInviteDialog(context, showOwnCode: widget.showOwnCode);
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.shrink());
}
