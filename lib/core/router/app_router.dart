import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/ui/placeholder/placeholder_data.dart';
import 'package:khatwa/ui/screens/groups/groups_screen.dart';
import 'package:khatwa/ui/screens/login/login_screen.dart';
import 'package:khatwa/ui/screens/mushaf/mushaf_screen.dart';
import 'package:khatwa/ui/screens/notifications/notifications_screen.dart';
import 'package:khatwa/ui/screens/profile/profile_screen.dart';
import 'package:khatwa/ui/screens/ranking/ranking_screen.dart';
import 'package:khatwa/ui/screens/wird/wird_screen.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:material_ui/material_ui.dart';

/// The one theme notifier the whole app shares.
///
/// The design shell ([AppShell]) and the Settings day/night switch
/// ([ProfileScreen]) both use this instance; `lib/app.dart` listens
/// to it for `MaterialApp.themeMode` and seeds it once from the
/// persisted `themeModeControllerProvider` preference. Persisting a
/// new choice back to SharedPreferences is a wiring-stage TODO.
final ThemeModeNotifier khatwaThemeNotifier = ThemeModeNotifier();

/// Root navigator key so app-level dialogs (e.g. updates) can present above
/// the router from outside the widget tree.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// Route table. The app is one shell (the design's view stack lives inside
/// it) plus the login screen and the immersive mushaf reader.
final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/login',
  routes: <RouteBase>[
    GoRoute(path: '/login', builder: (context, state) => const _LoginRoute()),
    GoRoute(path: '/', builder: (context, state) => const AppShell()),
    GoRoute(
      path: '/read/:page',
      builder: (context, state) => MushafReaderPage(
        page: int.tryParse(state.pathParameters['page'] ?? '') ?? 1,
      ),
    ),
  ],
);

/// The login route: the design [LoginScreen] wired to the repo's real
/// Google sign-in flow (the old screen's behaviour, unchanged).
class _LoginRoute extends ConsumerStatefulWidget {
  const _LoginRoute();

  @override
  ConsumerState<_LoginRoute> createState() => _LoginRouteState();
}

class _LoginRouteState extends ConsumerState<_LoginRoute> {
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    // Already signed in (e.g. returning session): go straight home.
    final session = ref.watch(authStateChangesProvider).value?.session;
    if (session != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/');
      });
    }
    // Sign-in completed while on this screen: go home.
    ref.listen(authStateChangesProvider, (_, next) {
      if (next.value?.session != null && mounted) context.go('/');
    });
    return LoginScreen(
      onGoogleSignIn: _signIn,
      isLoading: _busy,
      errorMessage: _error,
    );
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
    } on Object {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).loginFailed);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// Navigation shell: the 4 bottom tabs.
///
/// Tab state is preserved with an IndexedStack: switching tabs
/// never redraws the tab, never loses scroll position, and never
/// shows a blank screen. The newly shown tab fades in over
/// 180ms (opacity 0 → 1 + 6px rise, the HTML `.view` fade). The
/// rising circle + wave in the bottom nav travel across to the
/// new tab over 480ms. Tapping the current tab scrolls that tab
/// to the top.
///
/// Labels come from AppLocalizations (Arabic first). The profile
/// screen is NOT a tab: it opens from the top-bar avatar.
class AppShell extends StatefulWidget {
  /// Optional external notifier. If given, the caller (e.g. main.dart)
  /// owns it and wires it to MaterialApp.themeMode; otherwise the
  /// shell creates and owns its own.
  ///
  /// [initialIndex] is the tab shown first (0 = Today). The preview
  /// harness uses it so a tab's screenshot renders inside the shell
  /// — with the scaffold background and the bottom-anchored bottom
  /// nav — instead of as a bare screen.
  const AppShell({
    super.key,
    this.themeNotifier,
    this.initialIndex = 0,
    this.showEmptyToday = false,
  });

  final ThemeModeNotifier? themeNotifier;
  final int initialIndex;

  /// Preview/demo: render the Today tab as a user in no group,
  /// so the empty state is seen inside the shell with the
  /// bottom nav — never as a bare card.
  final bool showEmptyToday;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index = widget.initialIndex;

  /// Tabs visited before the current one, most recent last. The
  /// system back button walks back through them (newest first)
  /// instead of exiting the app straight away — tapping Groups
  /// from Today, then back, returns to Today.
  final List<int> _tabHistory = <int>[];

  /// Second-press exit: the first back press on a main tab with an
  /// empty tab history only arms the exit and shows a toast; a
  /// second press within [_exitWindow] exits the app. The HTML
  /// prototype is a single web page with no exit concept, so the
  /// standard Android-app behaviour is used here: an abrupt exit
  /// from an accidental back press is the thing to avoid, while
  /// exit itself must stay one deliberate press away.
  bool _exitArmed = false;
  Timer? _exitTimer;
  static const Duration _exitWindow = Duration(seconds: 2);

  /// Owns the day/night switch. In the repo, the shared
  /// [khatwaThemeNotifier] is used, so the shell never owns or
  /// disposes it; a caller-passed notifier stays the caller's.
  late final ThemeModeNotifier _themeNotifier =
      widget.themeNotifier ?? khatwaThemeNotifier;
  late final bool _ownsNotifier = false;

  final List<ScrollController> _scrollControllers = <ScrollController>[
    ScrollController(),
    ScrollController(),
    ScrollController(),
    ScrollController(),
  ];

  @override
  void dispose() {
    _exitTimer?.cancel();
    for (final c in _scrollControllers) {
      c.dispose();
    }
    if (_ownsNotifier) {
      _themeNotifier.dispose();
    }
    super.dispose();
  }

  void _disarmExit() {
    _exitTimer?.cancel();
    _exitTimer = null;
    if (_exitArmed) setState(() => _exitArmed = false);
  }

  /// System back on a main tab, after [PopScope] vetoed the pop
  /// (`didPop` false). Order: close a toast / FX first, then walk
  /// back through the tab history, then arm the exit confirm.
  void _handleBackInvoked(bool didPop) {
    if (didPop) return;
    if (KhatwaOverlays.blockingVisible.value) {
      // A toast / FX is up: this press only dismisses it.
      _disarmExit();
      KhatwaOverlays.dismissActive();
      return;
    }
    if (_tabHistory.isNotEmpty) {
      _disarmExit();
      setState(() => _index = _tabHistory.removeLast());
      return;
    }
    // Root tab, nothing to go back to: arm the exit and toast once.
    // blocksBack false: the toast itself must not block the second
    // press that exits the app.
    final l10n = AppLocalizations.of(context);
    setState(() => _exitArmed = true);
    KhatwaToast.show(
      context,
      title: l10n.pressBackAgainToExit,
      blocksBack: false,
    );
    _exitTimer?.cancel();
    _exitTimer = Timer(_exitWindow, () {
      if (mounted) setState(() => _exitArmed = false);
    });
  }

  void _onTap(int index) {
    if (index == _index) {
      // Tapping the current tab scrolls it to the top.
      if (_scrollControllers[index].hasClients) {
        _scrollControllers[index].animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    // Leaving a tab records it, so back returns to it.
    _disarmExit();
    setState(() {
      if (_tabHistory.isEmpty || _tabHistory.last != _index) {
        _tabHistory.add(_index);
        if (_tabHistory.length > 20) _tabHistory.removeAt(0);
      }
      _index = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Wave bottom nav (exact copy of the wave test space
    // `shryt-tnql-khtw-lmwj`): 118px bar whose top edge waves
    // around the floating circle, bottom-anchored and connected
    // at the bottom, full width. The tab views keep 122px of
    // bottom padding, so nothing hides under it.
    // The shell is the root route: a back press here must not exit
    // the app abruptly. The PopScope vetoes the pop while a toast /
    // FX is up, while tab history is non-empty, or while the exit
    // is not yet armed; [_handleBackInvoked] decides what the
    // vetoed press does. A second press within the exit window
    // (canPop true) exits. Pushed sub-screens have their own
    // [KhatwaBackScope], and sheets/dialogs are routes of their
    // own, so back closes them before it ever reaches this scope.
    return ValueListenableBuilder<bool>(
      valueListenable: KhatwaOverlays.blockingVisible,
      builder: (context, blocking, child) {
        return PopScope(
          canPop: !blocking && _tabHistory.isEmpty && _exitArmed,
          onPopInvokedWithResult: (didPop, result) =>
              _handleBackInvoked(didPop),
          child: child!,
        );
      },
      child: Scaffold(
        body: Stack(
          children: <Widget>[
            IndexedStack(
              index: _index,
              children: <Widget>[
                _TabTransition(
                  active: _index == 0,
                  child: WirdScreen(
                    scrollController: _scrollControllers[0],
                    onOpenProfile: () => _openProfile(context),
                    onOpenNotifications: () => _openNotifications(context),
                    initialGroups: widget.showEmptyToday ? const [] : null,
                    onSwitchToGroups: () => _onTap(2),
                  ),
                ),
                _TabTransition(
                  active: _index == 1,
                  child: MushafScreen(scrollController: _scrollControllers[1]),
                ),
                _TabTransition(
                  active: _index == 2,
                  child: GroupsScreen(scrollController: _scrollControllers[2]),
                ),
                _TabTransition(
                  active: _index == 3,
                  child: RankingScreen(scrollController: _scrollControllers[3]),
                ),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: KhatwaBottomNav(
                currentIndex: _index,
                onTap: _onTap,
                // HTML `.ndot`: the red dot on the Today tab while
                // any group still has members who have not finished.
                // TODO(provider): derive from real groups, not the
                // demo placeholder list.
                todayDotVisible: PlaceholderData.groups.any(
                  (g) => g.doneCount < g.memberCount,
                ),
                labels: <String>[
                  l10n.today,
                  l10n.mushaf,
                  l10n.myGroups,
                  l10n.ranking,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openProfile(BuildContext context) {
    Navigator.of(context).push(
      KhatwaSubRoute<void>(
        builder: (_) => ProfileScreen(themeNotifier: _themeNotifier),
      ),
    );
  }

  void _openNotifications(BuildContext context) {
    // HTML: the bell opens the notifications bottom sheet
    // (openSheet("#notifSheet")), it does not navigate to a screen.
    unawaited(NotificationsScreen.show(context));
  }
}

/// Tab entrance — the HTML `.view` fade: opacity 0 → 1 with a
/// 6px rise (`@keyframes fade`), 180ms. The outgoing tab is
/// hidden by the IndexedStack, so there is no blank frame in
/// between. Tabs stay alive (no redraw, no lost scroll position).
class _TabTransition extends StatefulWidget {
  const _TabTransition({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_TabTransition> createState() => _TabTransitionState();
}

class _TabTransitionState extends State<_TabTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  late final Animation<double> _animation = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.forward();
  }

  @override
  void didUpdateWidget(_TabTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final t = _animation.value;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 6 * (1 - t)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
