import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/repositories/profile_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:khatwa/ui/widgets/design/verified_owner_badge.dart';
import 'package:material_ui/material_ui.dart';

class _FakeProfileRepository extends ProfileRepository {
  _FakeProfileRepository(this.owner);

  final String? owner;

  @override
  Future<String?> fetchVerifiedOwnerId() async => owner;
}

void main() {
  const ownerId = 'owner-id';
  const otherId = 'other-id';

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
      home: Scaffold(body: Center(child: child)),
    ),
  );

  testWidgets('the silver badge shows only for the verified owner', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileRepositoryProvider.overrideWithValue(
            _FakeProfileRepository(ownerId),
          ),
        ],
        child: app(
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('المالك'),
              VerifiedOwnerBadge(userId: ownerId),
              Text('عضو'),
              VerifiedOwnerBadge(userId: otherId),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SilverSeal), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no badge renders when the server names no owner', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileRepositoryProvider.overrideWithValue(
            _FakeProfileRepository(null),
          ),
        ],
        child: app(const VerifiedOwnerBadge(userId: ownerId)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SilverSeal), findsNothing);
  });

  testWidgets('tapping the badge opens the owner note at the bottom', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileRepositoryProvider.overrideWithValue(
            _FakeProfileRepository(ownerId),
          ),
        ],
        child: app(const VerifiedOwnerBadge(userId: ownerId)),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(VerifiedOwnerBadge)),
    );
    await tester.tap(find.byType(SilverSeal));
    await tester.pumpAndSettle();
    expect(find.text(l10n.verifiedOwnerTitle), findsOneWidget);
    expect(find.text(l10n.verifiedOwnerSubtitle), findsOneWidget);
    expect(find.text(l10n.verifiedOwnerNote), findsOneWidget);
    expect(
      <String>{
        l10n.verifiedOwnerTitle,
        l10n.verifiedOwnerSubtitle,
        l10n.verifiedOwnerNote,
      }.length,
      3,
    );
    await tester.ensureVisible(find.text(l10n.close));
    await tester.tap(find.text(l10n.close));
    await tester.pumpAndSettle();
    expect(find.text(l10n.verifiedOwnerTitle), findsNothing);
    expect(find.text(l10n.verifiedOwnerSubtitle), findsNothing);
    expect(find.text(l10n.verifiedOwnerNote), findsNothing);
  });
}
