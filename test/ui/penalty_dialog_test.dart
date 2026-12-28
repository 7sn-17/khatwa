import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/time/countdown_label.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/reports/reports_penalties_screen.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The sanction dialog's length picker.
///
/// The window is the server's; the client only names a **preset**, and a
/// time-boxed kind may not be applied without one — that is what keeps «no
/// indefinite sanctions from the UI» a real rule rather than a habit.
void main() {
  /// A real phone's surface, so `ScreenUtil` scales exactly as it does on the
  /// device (the harness default of 800×600 would double every `.w`/`.sp`).
  void phone(WidgetTester tester, {Size size = const Size(392.73, 800.73)}) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget app({
    required ThemeData theme,
    required bool appScope,
    TextScaler textScaler = TextScaler.noScaling,
    Future<void> Function(BuildContext)? onOpen,
    Widget? child,
  }) => ScreenUtilInit(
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
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: inner!,
      ),
      home: Scaffold(
        body: Center(
          child:
              child ??
              Builder(
                builder: (context) => TextButton(
                  onPressed: onOpen == null ? null : () => onOpen(context),
                  child: const Text('open'),
                ),
              ),
        ),
      ),
    ),
  );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(TextField).first));

  testWidgets('a type with no window shows no length picker', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        theme: AppTheme.light,
        appScope: false,
        onOpen: (context) =>
            showPenaltyDialog(context, memberName: 'هو', appScope: false),
      ),
    );
    await open(tester);
    final l10n = l10nOf(tester);
    expect(find.text(l10n.sanctionPresetLabel), findsNothing);
    // The group dialog never offers the app-only kinds, but does offer its own.
    expect(find.text(l10n.penaltyAppBan), findsNothing);
    expect(find.text(l10n.penaltySuspend), findsNothing);
    expect(find.text(l10n.penaltyGroupBan), findsOneWidget);
  });

  testWidgets('a time-boxed type reveals its presets and requires one', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        theme: AppTheme.light,
        appScope: false,
        onOpen: (context) =>
            showPenaltyDialog(context, memberName: 'هو', appScope: false),
      ),
    );
    await open(tester);
    final l10n = l10nOf(tester);

    await tester.tap(find.text(l10n.penaltyMute));
    await tester.pumpAndSettle();

    expect(find.text(l10n.sanctionPresetLabel), findsOneWidget);
    expect(find.text(l10n.sanctionPreset24h), findsOneWidget);
    expect(find.text(l10n.sanctionPreset7d), findsOneWidget);
    // The mute never offers a month.
    expect(find.text(l10n.sanctionPreset30d), findsNothing);

    // A reason is there, but no length: the server would refuse, so the dialog
    // refuses first.
    await tester.enterText(find.byType(TextField).first, 'إسكات لمدة');
    final submit = find.widgetWithText(KhatwaButton, l10n.reportApplyPenalty);
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text(l10n.sanctionPresetRequired), findsOneWidget);
  });

  testWidgets('the chosen preset and reason travel in the draft', (
    tester,
  ) async {
    phone(tester);
    PenaltyDraft? draft;
    await tester.pumpWidget(
      app(
        theme: AppTheme.light,
        appScope: false,
        onOpen: (context) async {
          draft = await showPenaltyDialog(
            context,
            memberName: 'هو',
            appScope: false,
          );
        },
      ),
    );
    await open(tester);
    final l10n = l10nOf(tester);

    await tester.tap(find.text(l10n.penaltyMute));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.sanctionPreset7d));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'إسكات سبعة أيام');
    await tester.pumpAndSettle();

    // The double confirm: the first tap only asks again. The card's body
    // scrolls, so the button is scrolled into view before each tap.
    final submit = find.widgetWithText(KhatwaButton, l10n.reportApplyPenalty);
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(draft, isNull, reason: 'one tap is not a decision');

    // The confirm state's subtitle is longer, so the button is lower: scroll
    // again, then confirm.
    final confirm = find.widgetWithText(KhatwaButton, l10n.penaltyConfirmLabel);
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(draft?.type, 'mute');
    expect(draft?.preset, '7d');
    expect(draft?.reason, 'إسكات سبعة أيام');
  });

  testWidgets('an app-scope dialog offers the app-only kinds', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        theme: AppTheme.light,
        appScope: true,
        onOpen: (context) =>
            showPenaltyDialog(context, memberName: 'هو', appScope: true),
      ),
    );
    await open(tester);
    final l10n = l10nOf(tester);

    // The app-level choices are distinct and offered; a group ban is not
    // offered when no group is named (global report).
    expect(find.text(l10n.penaltyAppBan), findsOneWidget);
    expect(find.text(l10n.penaltySuspend), findsOneWidget);
    expect(find.text(l10n.penaltyGroupBan), findsNothing);
  });

  testWidgets('a points deduction carries the chosen amount', (tester) async {
    phone(tester);
    PenaltyDraft? draft;
    await tester.pumpWidget(
      app(
        theme: AppTheme.light,
        appScope: true,
        onOpen: (context) async {
          draft = await showPenaltyDialog(
            context,
            memberName: 'هو',
            appScope: true,
          );
        },
      ),
    );
    await open(tester);
    final l10n = l10nOf(tester);

    await tester.tap(find.text(l10n.penaltyPoints));
    await tester.pumpAndSettle();
    expect(find.text(l10n.penaltyAmountLabel), findsOneWidget);
    await tester.tap(find.text(l10n.penaltyAmount50));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'خصم بسبب البلاغ');
    await tester.pumpAndSettle();

    final submit = find.widgetWithText(KhatwaButton, l10n.reportApplyPenalty);
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(KhatwaButton, l10n.penaltyConfirmLabel);
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(draft?.type, 'points_deduction');
    expect(draft?.params['amount'], 50);
  });

  testWidgets('the dialog draws in dark mode at a large text scale', (
    tester,
  ) async {
    // A narrow phone at 1.3×: the chips still lay out and nothing overflows.
    phone(tester, size: const Size(360, 640));
    await tester.pumpWidget(
      app(
        theme: AppTheme.dark,
        appScope: true,
        textScaler: const TextScaler.linear(1.3),
        onOpen: (context) =>
            showPenaltyDialog(context, memberName: 'هو', appScope: true),
      ),
    );
    await open(tester);
    final l10n = l10nOf(tester);

    await tester.tap(find.text(l10n.penaltyMute));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(l10n.sanctionPreset7d), findsOneWidget);
  });

  testWidgets('the countdown renders in both themes at 1.3x', (tester) async {
    phone(tester);
    final l10n = lookupAppLocalizations(const Locale('ar'));
    final now = DateTime.utc(2026, 12, 15, 10);
    final text = sanctionCountdown(now.add(const Duration(days: 3)), now, l10n);

    for (final theme in <ThemeData>[AppTheme.light, AppTheme.dark]) {
      await tester.pumpWidget(
        app(
          theme: theme,
          appScope: false,
          textScaler: const TextScaler.linear(1.3),
          child: Text(text),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(text), findsOneWidget);
    }
  });
}
