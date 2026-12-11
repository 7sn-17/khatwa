import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_load_gate.dart';
import 'package:khatwa/ui/widgets/design/khatwa_skeleton.dart';
import 'package:khatwa/ui/widgets/design/khatwa_ui.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The loading engine's contract, proven rather than asserted in prose:
///
///   * a fetch that lands inside 300 ms never shows a skeleton;
///   * a fetch that takes longer shows it — and only after the gate;
///   * data that already exists paints at once (a refresh or a Realtime push is
///     instant, never a reload);
///   * a failed first fetch shows one honest sentence and a working Retry,
///     never a skeleton left spinning;
///   * a busy button keeps its exact size and swallows a second tap.
///
/// These are the acceptance criteria a widget test *can* hold down; the
/// slow-network and Realtime passes need a phone.
void main() {
  const skeletonKey = ValueKey<String>('skeleton');
  const dataKey = ValueKey<String>('data');

  /// Wraps the gate the way the app does (screen util, the Arabic
  /// localisations, the real theme), so nothing is tested in a vacuum.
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

  testWidgets('a load that finishes under the gate never shows a skeleton', (
    tester,
  ) async {
    final key = GlobalKey<_HostState>();
    await tester.pumpWidget(app(_Host(key: key)));

    // 50 ms in, the data lands: the skeleton must never have been drawn.
    await tester.pump(const Duration(milliseconds: 50));
    key.currentState!.set(const AsyncValue<int>.data(7));
    await tester.pump();

    expect(find.byKey(skeletonKey), findsNothing);
    expect(find.byKey(dataKey), findsOneWidget);

    // …and not even when the gate's own 300 ms elapses. Pumping past it also
    // proves no timer was left pending.
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(skeletonKey), findsNothing);
    expect(find.byKey(dataKey), findsOneWidget);
  });

  testWidgets('a load slower than the gate shows the skeleton, after 300ms', (
    tester,
  ) async {
    final key = GlobalKey<_HostState>();
    await tester.pumpWidget(app(_Host(key: key)));

    await tester.pump(const Duration(milliseconds: 299));
    expect(find.byKey(skeletonKey), findsNothing);
    expect(find.byKey(dataKey), findsNothing);

    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byKey(skeletonKey), findsOneWidget);

    // The data then replaces it (the 150 ms fade is cosmetic; the swap is
    // real).
    key.currentState!.set(const AsyncValue<int>.data(7));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(skeletonKey), findsNothing);
    expect(find.byKey(dataKey), findsOneWidget);
  });

  testWidgets('data that already exists paints at once, mid-refresh', (
    tester,
  ) async {
    // Exactly what a Riverpod refresh looks like: the previous value stays in
    // state while the provider loads again. No skeleton over real data.
    var calls = 0;
    final provider = FutureProvider<int>((ref) {
      calls++;
      // The first read answers at once (synchronously); the refresh never
      // answers, so the provider stays `isLoading` with the old value in state.
      if (calls == 1) return 7;
      return Completer<int>().future;
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: app(
          Consumer(
            builder: (context, ref, _) => KhatwaLoadGate<int>(
              value: ref.watch(provider),
              onRetry: () {},
              skeleton: const SizedBox(
                key: ValueKey<String>('skeleton'),
                width: 200,
                height: 80,
              ),
              builder: (context, data) =>
                  Text('$data', key: const ValueKey<String>('data')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(dataKey), findsOneWidget);

    container.invalidate(provider);
    await tester.pump();
    expect(find.byKey(dataKey), findsOneWidget);
    expect(find.byKey(skeletonKey), findsNothing);

    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(skeletonKey), findsNothing);
    expect(find.byKey(dataKey), findsOneWidget);
  });

  testWidgets('a failed first load shows one sentence and a working Retry', (
    tester,
  ) async {
    var retries = 0;
    final key = GlobalKey<_HostState>();
    await tester.pumpWidget(app(_Host(key: key, onRetry: () => retries++)));
    key.currentState!.set(
      const AsyncValue<int>.error('offline', StackTrace.empty),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    expect(find.byKey(skeletonKey), findsNothing);
    expect(find.text(l10n.errorLoadFailed), findsOneWidget);

    await tester.tap(find.text(l10n.retry));
    await tester.pump();
    expect(retries, 1);
  });

  testWidgets('the skeleton shimmers, and goes flat under reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const Center(child: KhatwaSkeleton(width: 120, height: 44))),
    );
    await tester.pump();
    expect(find.byType(ShaderMask), findsOneWidget);

    await tester.pumpWidget(
      app(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: KhatwaSkeleton.circle(size: 40)),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.byType(KhatwaSkeleton), findsOneWidget);
  });

  testWidgets('a busy button keeps its size, shows a spinner, eats the tap', (
    tester,
  ) async {
    var taps = 0;
    final key = GlobalKey<_ButtonHostState>();
    await tester.pumpWidget(app(_ButtonHost(key: key, onTap: () => taps++)));

    final before = tester.getSize(find.byType(KhatwaButton));
    await tester.tap(find.byType(KhatwaButton));
    await tester.pump();
    expect(taps, 1);

    key.currentState!.setBusy(true);
    await tester.pump();

    expect(tester.getSize(find.byType(KhatwaButton)), before);
    expect(find.byType(KhatwaSpinner), findsOneWidget);
    // The label is still laid out underneath (it is what fixes the size).
    expect(find.text('حفظ'), findsOneWidget);

    await tester.tap(find.byType(KhatwaButton), warnIfMissed: false);
    await tester.pump();
    expect(taps, 1, reason: 'a second tap must not get through');
  });
}

/// A screen stand-in: the gate over a value the test moves by hand.
class _Host extends StatefulWidget {
  const _Host({this.onRetry, super.key});

  final VoidCallback? onRetry;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  AsyncValue<int> _value = const AsyncValue<int>.loading();

  void set(AsyncValue<int> next) => setState(() => _value = next);

  @override
  Widget build(BuildContext context) => KhatwaLoadGate<int>(
    value: _value,
    onRetry: widget.onRetry ?? () {},
    skeleton: const SizedBox(
      key: ValueKey<String>('skeleton'),
      width: 200,
      height: 80,
    ),
    builder: (context, data) =>
        Text('$data', key: const ValueKey<String>('data')),
  );
}

/// A stand-in for a mutation button.
class _ButtonHost extends StatefulWidget {
  const _ButtonHost({required this.onTap, super.key});

  final VoidCallback onTap;

  @override
  State<_ButtonHost> createState() => _ButtonHostState();
}

class _ButtonHostState extends State<_ButtonHost> {
  bool _busy = false;

  void setBusy(bool busy) => setState(() => _busy = busy);

  @override
  Widget build(BuildContext context) => Center(
    child: KhatwaButton(
      label: 'حفظ',
      busy: _busy,
      onPressed: _busy ? null : widget.onTap,
    ),
  );
}
