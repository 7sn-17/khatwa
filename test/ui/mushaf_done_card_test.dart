import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_done_card.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The wird completion card: the owner's exact words, **exactly two** actions,
/// and an answer that cannot be lost to a tap outside or a back press.
void main() {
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

  /// Pumps a host that opens the card on a tap and records its answer.
  Future<WirdDoneChoice? Function()> openCard(
    WidgetTester tester, {
    bool completed = true,
  }) async {
    WirdDoneChoice? choice;
    var opened = false;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              opened = true;
              choice = await showMushafWirdDoneDialog(
                context,
                pages: 10,
                completed: completed,
              );
            },
            child: const Text('افتح'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
    return () => choice;
  }

  testWidgets("the card says the owner's words, with the pages done", (
    tester,
  ) async {
    await openCard(tester);
    expect(
      find.text('ما شاء الله! أحسنت، لقد أتممت وردك اليومي.'),
      findsOneWidget,
    );
    expect(
      find.text('تقبّل الله منك وجعل القرآن نوراً لقلبك.'),
      findsOneWidget,
    );
    expect(find.text('أُنجز ورد اليوم'), findsOneWidget);
    expect(find.text('10 صفحات'), findsOneWidget);
  });

  testWidgets('crossing the portion without reading it in full asks honestly', (
    tester,
  ) async {
    await openCard(tester, completed: false);
    expect(find.text('وصلت إلى ما بعد ورد اليوم'), findsOneWidget);
    expect(
      find.text('يمكنك الآن إنهاء ورد اليوم، أو بدء مزايدة لمواصلة القراءة.'),
      findsOneWidget,
    );
    expect(find.text('نهاية ورد اليوم'), findsOneWidget);
    expect(
      find.text('ما شاء الله! أحسنت، لقد أتممت وردك اليومي.'),
      findsNothing,
    );
    // The same two answers, no third way out.
    expect(find.text('إنهاء الورد'), findsOneWidget);
    expect(find.text('مزايدة'), findsOneWidget);
    expect(find.byType(ElevatedButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsOneWidget);
  });

  testWidgets('exactly two actions: finish the wird, or mazayada', (
    tester,
  ) async {
    await openCard(tester);
    // One gold action and one quiet one — no third way out.
    expect(find.text('إنهاء الورد'), findsOneWidget);
    expect(find.text('مزايدة'), findsOneWidget);
    expect(find.byType(ElevatedButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(find.byType(TextButton), findsOneWidget); // the host's own opener
  });

  testWidgets('a tap outside and a back press both leave the question open', (
    tester,
  ) async {
    await openCard(tester);
    // Outside the card: the barrier is not dismissible.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('مزايدة'), findsOneWidget);
    // And the system's own pop (the back press) is refused by the card.
    await tester.state<NavigatorState>(find.byType(Navigator).first).maybePop();
    await tester.pumpAndSettle();
    expect(find.text('مزايدة'), findsOneWidget);
  });

  testWidgets('«مزايدة» answers with the session', (tester) async {
    final answer = await openCard(tester);
    await tester.ensureVisible(find.text('مزايدة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مزايدة'));
    await tester.pumpAndSettle();
    expect(answer(), WirdDoneChoice.mazayada);
    expect(find.text('مزايدة'), findsNothing);
  });

  testWidgets('«إنهاء الورد» answers with the end', (tester) async {
    final answer = await openCard(tester);
    await tester.ensureVisible(find.text('إنهاء الورد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إنهاء الورد'));
    await tester.pumpAndSettle();
    expect(answer(), WirdDoneChoice.finish);
  });
}
