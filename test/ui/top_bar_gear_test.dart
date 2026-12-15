import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The gear badge on اليوم's avatar.
///
/// The avatar has always opened Settings; nothing said so. The badge is a
/// discoverability cue, not a second control: the whole avatar is still the
/// button, and the badge must read over a photo and over the letter disc, in
/// light and in dark, at 1.3× and in RTL.
void main() {
  Widget harness({
    ThemeData? theme,
    String? avatarUrl,
    TextScaler textScaler = TextScaler.noScaling,
    TextDirection direction = TextDirection.rtl,
    VoidCallback? onAvatarTap,
  }) => ScreenUtilInit(
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
    builder: (context, _) => MaterialApp(
      theme: theme ?? AppTheme.light,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<Object>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, inner) => Directionality(
        textDirection: direction,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: inner!,
        ),
      ),
      home: Scaffold(
        body: KhatwaTopBar(
          onAvatarTap: onAvatarTap ?? () {},
          onBellTap: () {},
          onMegaphoneTap: () {},
          userName: 'حسن',
          avatarUrl: avatarUrl,
        ),
      ),
    ),
  );

  testWidgets('the gear badge is drawn on the header avatar', (tester) async {
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.settings), findsOneWidget);
    expect(find.byType(KhatwaAvatar), findsOneWidget);
  });

  testWidgets('the whole avatar still opens Settings', (tester) async {
    var taps = 0;
    await tester.pumpWidget(harness(onAvatarTap: () => taps++));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(KhatwaAvatar));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('the badge is there over a photo avatar too', (tester) async {
    await tester.pumpWidget(
      harness(avatarUrl: 'https://example.invalid/me.png'),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.settings), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark mode draws the badge', (tester) async {
    await tester.pumpWidget(harness(theme: AppTheme.dark));
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.settings), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('1.3x in RTL overflows nothing', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(harness(textScaler: const TextScaler.linear(1.3)));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byIcon(LucideIcons.settings), findsOneWidget);
  });

  testWidgets('a screen reader hears that the avatar opens Settings', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(tester.element(find.byType(KhatwaAvatar)));
    // The label lives on the wrapper `Semantics`, asserted at the widget level
    // so it does not depend on how the tree merges its nodes.
    final labels = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .map((node) => node.properties.label)
        .whereType<String>();
    expect(labels, contains(l10n.settingsTitle));
  });
}
