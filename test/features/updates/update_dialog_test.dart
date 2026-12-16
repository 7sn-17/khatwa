import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/update_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// The update window's own promises.
///
/// The one that matters most here is the third door: «تحميل من تيليجرام» is
/// **always** in the dialog, never only after the download link failed —
/// whether `github.com` answers on the member's connection is not something
/// this app can know (owner, 2026-12-16d).
void main() {
  /// A real phone's surface, so the dialog is laid out at the size it meets.
  void phone(WidgetTester tester, {Size size = const Size(392.73, 800.73)}) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget app({
    required Future<void> Function(BuildContext) onOpen,
    TextScaler textScaler = TextScaler.noScaling,
    ThemeData? theme,
  }) => MaterialApp(
    theme: theme ?? AppTheme.light,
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
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => onOpen(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );

  Future<void> openUpdate(
    WidgetTester tester, {
    required Future<bool> Function() onUpdate,
    required Future<bool> Function() onTelegram,
  }) async {
    await tester.tap(find.text('open'));
    await tester.pump();
    final context = tester.element(find.text('open'));
    unawaited(
      UpdateDialog.show(
        context,
        currentVersion: '1.0.4',
        newVersion: '1.1.0',
        whatsNew: 'عنوان\n• سطر أول\n• سطر ثانٍ',
        onUpdate: onUpdate,
        onTelegram: onTelegram,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the release channel is always offered, not only on failure', (
    tester,
  ) async {
    phone(tester);
    var telegramTaps = 0;
    var updateTaps = 0;
    await tester.pumpWidget(app(onOpen: (_) async {}));
    await openUpdate(
      tester,
      onUpdate: () async {
        updateTaps++;
        // The link opens: exactly the case where a "failure-only" hint would
        // never be shown.
        return true;
      },
      onTelegram: () async {
        telegramTaps++;
        return true;
      },
    );
    final l10n = AppLocalizations.of(tester.element(find.text('open')));

    expect(find.text(l10n.later), findsOneWidget);
    expect(find.text(l10n.updateNow), findsOneWidget);
    expect(find.text(l10n.updateTelegram), findsOneWidget);
    expect(find.text(l10n.updateTelegramHint), findsOneWidget);

    // It is a real door: tapping it opens the channel and never pops itself.
    await tester.tap(find.text(l10n.updateTelegram));
    await tester.pumpAndSettle();
    expect(telegramTaps, 1);
    expect(updateTaps, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a download link that will not open keeps the dialog open', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(app(onOpen: (_) async {}));
    await openUpdate(
      tester,
      onUpdate: () async => false,
      onTelegram: () async => true,
    );
    final l10n = AppLocalizations.of(tester.element(find.text('open')));

    await tester.tap(find.text(l10n.updateNow));
    await tester.pumpAndSettle();

    // Still there, with the channel button on it: closing would take the only
    // way out away from a member whose connection cannot reach GitHub.
    expect(find.text(l10n.updateTelegram), findsOneWidget);
    expect(find.text(l10n.updateLaunchFailed), findsOneWidget);
  });

  testWidgets('the dialog never overflows a short phone at a large font', (
    tester,
  ) async {
    phone(tester, size: const Size(320, 480));
    await tester.pumpWidget(
      app(onOpen: (_) async {}, textScaler: const TextScaler.linear(1.8)),
    );
    await openUpdate(
      tester,
      onUpdate: () async => true,
      onTelegram: () async => true,
    );

    // Every control is still in the tree — the card scrolls inside its cap
    // instead of painting overflow stripes.
    final l10n = AppLocalizations.of(tester.element(find.text('open')));
    expect(find.text(l10n.updateTelegram), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
