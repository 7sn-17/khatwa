import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/display_fix_marker.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/display_fix_row.dart';
import 'package:material_ui/material_ui.dart';

/// «إصلاح التشوهات البصرية» asks before it turns on (owner, 2026-12-13).
///
/// The switch costs the app its faster renderer, so the only acceptable
/// outcomes are: a member who says «إلغاء» is left exactly where they were, and
/// a member who says «تفعيل» gets the fix written down for the next launch.
void main() {
  late Directory directory;
  late File marker;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('khatwa_display_fix');
    marker = File('${directory.path}/$displayFixMarkerName');
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });
  });

  Widget app() {
    final container = ProviderContainer(
      overrides: [displayFixMarkerProvider.overrideWithValue(marker)],
    );
    addTearDown(container.dispose);
    return UncontrolledProviderScope(
      container: container,
      child: ScreenUtilInit(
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
          home: const Scaffold(
            body: Padding(padding: EdgeInsets.all(16), child: DisplayFixRow()),
          ),
        ),
      ),
    );
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(DisplayFixRow)));

  bool? switchValue(WidgetTester tester) =>
      tester.widget<Switch>(find.byType(Switch)).value;

  testWidgets('turning it ON asks first, and «إلغاء» keeps it OFF', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(switchValue(tester), isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(find.text(l10n.displayFixDialogTitle), findsOneWidget);
    expect(find.text(l10n.displayFixDialogBody), findsOneWidget);

    await tester.tap(find.text(l10n.displayFixCancel));
    await tester.pumpAndSettle();

    expect(find.text(l10n.displayFixDialogTitle), findsNothing);
    expect(switchValue(tester), isFalse, reason: 'cancelling decides nothing');
    expect(marker.existsSync(), isFalse, reason: 'nothing was written');
  });

  testWidgets('«تفعيل» turns it ON and asks for the restart', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    await tester.tap(find.text(l10n.displayFixEnable));
    await tester.pumpAndSettle();

    expect(marker.existsSync(), isTrue, reason: 'the next launch sees it');
    expect(switchValue(tester), isTrue);
    expect(find.text(l10n.displayFixRestartNeeded), findsOneWidget);
  });

  testWidgets('turning it OFF never asks', (tester) async {
    marker.createSync(recursive: true);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(switchValue(tester), isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(find.text(l10n.displayFixDialogTitle), findsNothing);
    expect(switchValue(tester), isFalse);
    expect(marker.existsSync(), isFalse);
  });
}
