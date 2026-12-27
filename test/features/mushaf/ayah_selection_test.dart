import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/ayah_selection.dart';
import 'package:material_ui/material_ui.dart';

const List<String> _names = <String>['الفاتحة', 'البقرة', 'آل عمران'];

String _name(int surah) => _names[surah - 1];

void main() {
  test('a single ayah copies its own reference', () {
    const selection = AyahSelection(<String>['2:255']);
    expect(selection.count, 1);
    expect(selection.reference(_name), 'البقرة 255');
  });

  test('a range inside one surah reads as from–to', () {
    const selection = AyahSelection(<String>['2:255', '2:256', '2:257']);
    expect(selection.count, 3);
    expect(selection.reference(_name), 'البقرة 255–257');
  });

  test('a range across surahs names both ends', () {
    const selection = AyahSelection(<String>['2:284', '3:1']);
    expect(selection.reference(_name), 'البقرة 284 - آل عمران 1');
  });

  test('the selection is a value, not an identity', () {
    const a = AyahSelection(<String>['2:1', '2:2']);
    const b = AyahSelection(<String>['2:1', '2:2']);
    const c = AyahSelection(<String>['2:1']);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(c));
    expect(a.contains('2:2'), isTrue);
    expect(a.contains('2:3'), isFalse);
  });

  test(
    'the light bar is cream, never the emerald ground the owner refused',
    () {
      const light = SelectionPalette(dark: false);
      const dark = SelectionPalette(dark: true);
      expect(light.ground, isNot(light.accent));
      expect(dark.ground, isNot(dark.accent));
      // Dark is the deep green the design asks for; light is a cream.
      expect(light.ground.computeLuminance(), greaterThan(0.8));
      expect(dark.ground.computeLuminance(), lessThan(0.1));
    },
  );

  test('every reader appearance gets a harmonised glass bar palette', () {
    expect(kReaderThemes, hasLength(12));
    for (final theme in kReaderThemes) {
      final p = SelectionPalette.fromTheme(theme);
      expect(p.ink, theme.ink, reason: theme.id);
      expect(p.accent, theme.accent, reason: theme.id);
      expect(p.ground, isNot(p.accent), reason: theme.id);
      expect(p.groundTop, isNot(p.ground), reason: theme.id);
      expect(p.border.a, greaterThan(0), reason: theme.id);
      final gap = (p.ink.computeLuminance() - p.ground.computeLuminance())
          .abs();
      expect(gap, greaterThan(0.35), reason: theme.id);
      if (theme.isDark) {
        expect(p.ground.computeLuminance(), lessThan(0.12), reason: theme.id);
      } else {
        expect(
          p.ground.computeLuminance(),
          greaterThan(0.75),
          reason: theme.id,
        );
      }
    }
  });

  testWidgets('the bar shows the count, the reference and its actions', (
    tester,
  ) async {
    var copied = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: AyahSelectionBar(
              palette: const SelectionPalette(dark: false),
              label: 'آيتان',
              reference: 'البقرة 255–256',
              actions: <AyahSelectionAction>[
                AyahSelectionAction(
                  icon: Icons.copy,
                  label: 'نسخ',
                  onTap: () => copied++,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('آيتان'), findsOneWidget);
    expect(find.text('البقرة 255–256'), findsOneWidget);
    expect(find.text('نسخ'), findsOneWidget);

    await tester.tap(find.text('نسخ'));
    await tester.pump();
    expect(copied, 1);
  });

  testWidgets('a busy action is a dead control, not a decorative one', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: AyahSelectionBar(
              palette: const SelectionPalette(dark: true),
              label: 'آية واحدة',
              reference: 'الفاتحة 1',
              actions: <AyahSelectionAction>[
                AyahSelectionAction(
                  icon: Icons.copy,
                  label: 'نسخ',
                  busy: true,
                  onTap: () => taps++,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('نسخ'));
    await tester.pump();
    expect(taps, 0);
  });
}
