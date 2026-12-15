import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/errors/suggestion_exception.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/data/repositories/suggestions_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/suggestions_provider.dart';
import 'package:khatwa/ui/screens/suggestions/send_suggestion_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// «إرسال الاقتراح» — the one button of the send sheet.
///
/// Reported from production: the button does nothing. These tests drive the
/// real sheet through its real route and prove the button's own contract —
/// dead until the title is long enough, alive after, exactly one post, and a
/// refusal that keeps the member's words.
class _Recorder extends SuggestionsRepository {
  _Recorder({this.fail});

  final SuggestionError? fail;
  int calls = 0;
  String? lastTitle;
  String? lastBody;

  @override
  Future<Suggestion> create({
    required String title,
    required String body,
    required SuggestionCategory category,
  }) async {
    calls++;
    lastTitle = title;
    lastBody = body;
    final kind = fail;
    if (kind != null) throw SuggestionException(kind);
    return Suggestion(
      id: 's1',
      title: title,
      body: body,
      category: category,
      status: SuggestionStatus.open,
      likesCount: 0,
      likedByMe: false,
    );
  }
}

void main() {
  Widget app(SuggestionsRepository repo) => ProviderScope(
    overrides: [
      // The whole test is a single scope, so the scoped-provider dependency
      // rule has nothing to protect here.
      // ignore: scoped_providers_should_specify_dependencies
      suggestionsRepositoryProvider.overrideWith((ref) => repo),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<Object>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => SendSuggestionSheet.show(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );

  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<AppLocalizations> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return AppLocalizations.of(
      tester.element(find.byType(SendSuggestionSheet)),
    );
  }

  testWidgets('a short title is refused in place, and nothing is sent', (
    tester,
  ) async {
    phone(tester);
    final repo = _Recorder();
    await tester.pumpWidget(app(repo));
    final l10n = await openSheet(tester);

    expect(find.text(l10n.suggestionsNotReady), findsOneWidget);

    // The report's own case: a compact Arabic title — «وضع ليلي» is seven
    // characters. The button used to do nothing at all.
    await tester.enterText(find.byType(TextField).first, 'وضع ليلي');
    await tester.pumpAndSettle();

    final send = find.text(l10n.suggestionsSubmit);
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(repo.calls, 0);
    expect(find.text(l10n.suggestionsErrorTitleShort), findsOneWidget);
    // The draft is kept, and the sheet did not close.
    expect(find.text('وضع ليلي'), findsOneWidget);
    expect(find.byType(SendSuggestionSheet), findsOneWidget);
  });

  testWidgets('the hint turns ready once the title is long enough', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(app(_Recorder()));
    final l10n = await openSheet(tester);

    await tester.enterText(find.byType(TextField).first, 'اقتراح جديد للتطبيق');
    await tester.pumpAndSettle();
    expect(find.text(l10n.suggestionsReady), findsOneWidget);
  });

  testWidgets('a ready draft posts exactly once and closes the sheet', (
    tester,
  ) async {
    phone(tester);
    final repo = _Recorder();
    await tester.pumpWidget(app(repo));
    final l10n = await openSheet(tester);

    await tester.enterText(find.byType(TextField).first, 'اقتراح جديد للتطبيق');
    await tester.enterText(find.byType(TextField).last, 'تفاصيل الاقتراح');
    await tester.pumpAndSettle();

    final send = find.text(l10n.suggestionsSubmit);
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(repo.calls, 1);
    expect(repo.lastTitle, 'اقتراح جديد للتطبيق');
    expect(repo.lastBody, 'تفاصيل الاقتراح');
    // The sheet closed itself only after the server answered.
    expect(find.byType(SendSuggestionSheet), findsNothing);
  });

  testWidgets('a refusal keeps the sheet open and the words in it', (
    tester,
  ) async {
    phone(tester);
    final repo = _Recorder(fail: SuggestionError.rateLimited);
    await tester.pumpWidget(app(repo));
    final l10n = await openSheet(tester);

    await tester.enterText(find.byType(TextField).first, 'اقتراح جديد للتطبيق');
    await tester.pumpAndSettle();

    final send = find.text(l10n.suggestionsSubmit);
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(repo.calls, 1);
    expect(find.byType(SendSuggestionSheet), findsOneWidget);
    expect(find.text(l10n.suggestionsErrorRateLimited), findsOneWidget);
    expect(find.text('اقتراح جديد للتطبيق'), findsOneWidget);
  });

  testWidgets('a second tap while the first is in flight sends one post', (
    tester,
  ) async {
    phone(tester);
    final repo = _Recorder();
    await tester.pumpWidget(app(repo));
    final l10n = await openSheet(tester);

    await tester.enterText(find.byType(TextField).first, 'اقتراح جديد للتطبيق');
    await tester.pumpAndSettle();

    final send = find.text(l10n.suggestionsSubmit);
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();

    // Two taps with no pump between them: the sheet is busy after the first.
    await tester.tap(send);
    await tester.tap(send, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(repo.calls, 1);
  });
}
