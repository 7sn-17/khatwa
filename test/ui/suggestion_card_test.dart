import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/suggestions/admin_suggestion_controls.dart';
import 'package:khatwa/ui/screens/suggestions/suggestion_card.dart';
import 'package:material_ui/material_ui.dart';

/// The card's contract: it shows what a suggestion is and nothing about who
/// wrote it or when — no name, no avatar, no «مجهول», no «اقتراحك», no date.
Suggestion _suggestion({
  int likes = 0,
  bool liked = false,
  SuggestionStatus status = SuggestionStatus.open,
  String body = '',
}) => Suggestion(
  id: 's1',
  title: 'تذكير قبل انتهاء اليوم',
  body: body,
  category: SuggestionCategory.newFeature,
  status: status,
  likesCount: likes,
  likedByMe: liked,
);

void main() {
  Widget app(Widget child) => ScreenUtilInit(
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
    builder: (context, _) => MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: child),
    ),
  );

  testWidgets('the card shows the title, the kind, the rank and the count', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        SuggestionCard(
          suggestion: _suggestion(likes: 4),
          rank: 1,
          onLike: () {},
        ),
      ),
    );

    expect(find.text('تذكير قبل انتهاء اليوم'), findsOneWidget);
    expect(find.text('ميزة جديدة'), findsOneWidget);
    expect(find.text('1'), findsOneWidget); // the rank circle
    expect(find.text('4'), findsOneWidget); // the like count
    // First place in like order carries the crown badge.
    expect(find.text('الأكثر طلباً'), findsOneWidget);
  });

  testWidgets('no rank and no crown when the position is not shown', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(SuggestionCard(suggestion: _suggestion(), onLike: () {})),
    );

    expect(find.text('الأكثر طلباً'), findsNothing);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('a body is drawn when the member wrote one', (tester) async {
    await tester.pumpWidget(
      app(
        SuggestionCard(
          suggestion: _suggestion(body: 'كيف ستعمل ولماذا تفيدنا'),
          onLike: () {},
        ),
      ),
    );
    expect(find.text('كيف ستعمل ولماذا تفيدنا'), findsOneWidget);
  });

  testWidgets('the like is the outline heart until it is liked', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      app(SuggestionCard(suggestion: _suggestion(), onLike: () => tapped++)),
    );
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsNothing);

    await tester.tap(find.byIcon(Icons.favorite_border));
    expect(tapped, 1);

    await tester.pumpWidget(
      app(
        SuggestionCard(
          suggestion: _suggestion(likes: 1, liked: true),
          onLike: () => tapped++,
        ),
      ),
    );
    expect(find.byIcon(Icons.favorite), findsOneWidget);
  });

  testWidgets('the admin tools are absent unless they are handed in', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(SuggestionCard(suggestion: _suggestion(), onLike: () {})),
    );
    expect(find.byType(AdminSuggestionControls), findsNothing);
    expect(find.text('إجراء المشرف'), findsNothing);

    await tester.pumpWidget(
      app(
        SuggestionCard(
          suggestion: _suggestion(),
          onLike: () {},
          adminControls: AdminSuggestionControls(
            suggestion: _suggestion(),
            onStatus: (_) {},
            onDelete: () {},
          ),
        ),
      ),
    );
    expect(find.text('إجراء المشرف'), findsOneWidget);
  });

  testWidgets('«قيد التنفيذ» shows its own badge', (tester) async {
    await tester.pumpWidget(
      app(
        SuggestionCard(
          suggestion: _suggestion(status: SuggestionStatus.inProgress),
          onLike: () {},
        ),
      ),
    );
    expect(find.text('قيد التنفيذ'), findsOneWidget);
  });
}
