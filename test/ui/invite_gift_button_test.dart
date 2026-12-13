import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/invite_gift_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Settings header's invitation action (owner, 2026-12-13).
///
/// A gift while a code can still be redeemed; a checkmark for ever after, drawn
/// from the server's `has_redeemed_invite` — never from local state.
void main() {
  Widget app({required bool redeemed, required VoidCallback onTap}) =>
      MaterialApp(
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
          body: Center(
            child: InviteGiftButton(redeemed: redeemed, onTap: onTap),
          ),
        ),
      );

  testWidgets('an unredeemed member sees a gift, and tapping opens the modal', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(app(redeemed: false, onTap: () => taps++));
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.gift), findsOneWidget);
    expect(find.byIcon(LucideIcons.check), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('inviteGift')));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('a redeemed member sees a checkmark, for ever', (tester) async {
    await tester.pumpWidget(app(redeemed: true, onTap: () {}));
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    expect(find.byIcon(LucideIcons.gift), findsNothing);
  });
}
