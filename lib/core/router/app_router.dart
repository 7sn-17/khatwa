import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/adhkar/application/adhkar_clock.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_reader_screen.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_tab_screen.dart';
import 'package:khatwa/features/prayer/application/prayer_providers.dart';
import 'package:khatwa/features/prayer/presentation/prayer_entry_screen.dart';
import 'package:khatwa/features/udda/presentation/udda_screen.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
import 'package:khatwa/logic/providers/open_adhkar_provider.dart';
import 'package:khatwa/logic/providers/open_admin_reports_provider.dart';
import 'package:khatwa/logic/providers/open_points_deductions_provider.dart';
import 'package:khatwa/logic/providers/open_ranking_provider.dart';
import 'package:khatwa/logic/providers/open_suggestion_provider.dart';
import 'package:khatwa/logic/providers/open_today_provider.dart';
import 'package:khatwa/logic/providers/ranking_provider.dart';
import 'package:khatwa/logic/providers/reading_activity_provider.dart';
import 'package:khatwa/logic/providers/selected_group_provider.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_screen.dart';
import 'package:khatwa/ui/screens/adhkar/open_adhkar_category.dart';
import 'package:khatwa/ui/screens/app_admin/admin_dashboard_screen.dart';
import 'package:khatwa/ui/screens/groups/groups_screen.dart';
import 'package:khatwa/ui/screens/login/login_screen.dart';
import 'package:khatwa/ui/screens/notifications/notifications_screen.dart';
import 'package:khatwa/ui/screens/onboarding/onboarding_screen.dart';
import 'package:khatwa/ui/screens/profile/profile_screen.dart';
import 'package:khatwa/ui/screens/ranking/ranking_screen.dart';
import 'package:khatwa/ui/screens/statistics/statistics_screen.dart';
import 'package:khatwa/ui/screens/suggestions/suggestions_screen.dart';
import 'package:khatwa/ui/screens/wird/wird_screen.dart';
import 'package:khatwa/ui/widgets/announcement_popup.dart';
import 'package:khatwa/ui/widgets/badge_celebration_host.dart';
import 'package:khatwa/ui/widgets/connectivity_watch.dart';
import 'package:khatwa/ui/widgets/design/points_sources_card.dart';
import 'package:khatwa/ui/widgets/first_run_prompts.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:khatwa/ui/widgets/referral_prompt.dart';
import 'package:khatwa/ui/widgets/tab_pager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_router.g.dart';

/// Root navigator key so app-level dialogs (e.g. updates) can present above
/// the router from outside the widget tree.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// SharedPreferences key: the onboarding screens have been shown once.
const String _kOnboardingSeenKey = 'onboarding_seen';

/// Route table. The app is one shell (the design's view stack lives inside
/// it) plus the first-launch onboarding screens, the login screen and the
/// immersive mushaf reader.
///
/// A provider rather than a top-level `final`, because `redirect` has to ask
/// two questions — is anyone signed in, and have the first-run screens been
/// seen — and those live behind `ref`. The router itself is built **once**
/// (`keepAlive`) and never rebuilt on an auth event: a new [GoRouter] would
/// throw away the member's place in the app. `refreshListenable` wakes the
/// redirect instead.
@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  final refresh = _AuthRefresh(ref);
  ref.onDispose(refresh.dispose);
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    // Every launch starts here; [redirect] decides where it really belongs, and
    // it decides *before* a route is built, so no wrong screen can flash.
    initialLocation: '/onboarding',
    refreshListenable: refresh,
    redirect: (context, state) => _redirect(ref, state),
    routes: <RouteBase>[
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const _OnboardingRoute(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const _LoginRoute()),
      GoRoute(path: '/', builder: (context, state) => const AppShell()),
      GoRoute(
        // The one reader, reachable by URL as well as by every in-app tap.
        path: '/read/:page',
        builder: (context, state) => MushafReaderScreen(
          initialPage: int.tryParse(state.pathParameters['page'] ?? '') ?? 1,
        ),
      ),
    ],
  );
}

/// The one place that decides which screen a location belongs to.
///
/// - **signed in:** the first-run screens and sign-in are behind us for
///   good, so both are replaced by home — a returning member never sees
///   onboarding, and never sees the login screen flash past while the session
///   is being noticed.
/// - **signed out:** nothing but the two entry screens is reachable (the reader
///   included), and the first-run screens only until they have been seen. This
///   is also what removes a member from the app's own screens the instant they
///   sign out.
///
/// Because it runs before a route is built, it can act on facts a screen
/// cannot: [session] is read synchronously off the client, while the auth
/// *stream* has not emitted yet.
String? _redirect(Ref ref, GoRouterState state) {
  final asked = state.matchedLocation;
  if (ref.read(sessionProvider) != null) {
    return asked == '/onboarding' || asked == '/login' ? '/' : null;
  }
  if (asked == '/onboarding' || asked == '/login') {
    final seen =
        ref.read(sharedPreferencesProvider).getBool(_kOnboardingSeenKey) ??
        false;
    if (asked == '/onboarding') return seen ? '/login' : null;
    return seen ? null : '/onboarding';
  }
  return '/login';
}

/// Asks the router to re-run `redirect` whenever the sign-in state changes.
///
/// That is what makes a sign-out leave the app's screens at once, and a
/// successful sign-in let the member straight in — without any screen deciding
/// either for itself.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(Ref ref) {
    ref.listen(authStateChangesProvider, (_, _) => notifyListeners());
  }
}

/// The onboarding route: three animated screens.
///
/// *Whether* they are shown is `redirect`'s decision, not this route's; all
/// this owns is the flag that records they were seen. «تخطّي» and the last
/// screen's «ابدأ رحلتك» both call [OnboardingScreen.onDone], which is
/// `_finish` — it writes the flag first, so a launch that dies right after
/// still counts as seen.
class _OnboardingRoute extends ConsumerStatefulWidget {
  const _OnboardingRoute();

  @override
  ConsumerState<_OnboardingRoute> createState() => _OnboardingRouteState();
}

class _OnboardingRouteState extends ConsumerState<_OnboardingRoute> {
  /// Marks the screens as seen, then continues — the redirect settles where to.
  Future<void> _finish() async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(_kOnboardingSeenKey, true);
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) => OnboardingScreen(onDone: _finish);
}

/// The login route: the design [LoginScreen] wired to the repo's real
/// Google sign-in flow.
///
/// Nothing here navigates: a successful sign-in changes the session, the router
/// refreshes and its `redirect` moves the member home. All this route owns is
/// the button's own state — waiting, or one clean sentence.
class _LoginRoute extends ConsumerStatefulWidget {
  const _LoginRoute();

  @override
  ConsumerState<_LoginRoute> createState() => _LoginRouteState();
}

class _LoginRouteState extends ConsumerState<_LoginRoute> {
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) => LoginScreen(
    onGoogleSignIn: _signIn,
    isLoading: _busy,
    errorMessage: _error,
  );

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
/// The tabs are one [KhatwaTabPager] — a `PageView` — so they can be **swiped**
/// as well as tapped, the way every app with a bottom bar behaves. State is
/// preserved the same way it always was, but by keep-alive instead of an
/// `IndexedStack`: a tab that has been shown once stays mounted (its scroll
/// position, its loaded data and its open providers included), and the rest are
/// built the first time they are visited.
///
/// Tapping a tab animates the pages to it over [kTabArrival] — the same
/// beat the bar's circle takes, so the two arrive together — and swiping
/// moves the bar's selection with it, mid-drag: the circle follows the
/// member's finger (see [KhatwaTabController.fingerPage]). Tapping the
/// current tab scrolls that tab to the top.
///
/// **The swipe can never fight another screen.** While any route is above the
/// shell — the Quran reader above all, whose horizontal gesture turns pages —
/// the pager's physics are `NeverScrollableScrollPhysics`, so the reader keeps
/// every gesture for itself. See [KhatwaTabPager].
///
/// Labels come from AppLocalizations (Arabic first). The profile
/// screen is NOT a tab: it opens from the top-bar avatar.
class AppShell extends ConsumerStatefulWidget {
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
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late int _index = widget.initialIndex;

  /// The swipeable tab surface: the pages themselves plus the finger position
  /// the bottom bar follows while they are being dragged.
  late final KhatwaTabController _pager = KhatwaTabController(
    initialPage: widget.initialIndex,
  );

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

  /// Scroll controller for the mushaf screen pushed from «عُدّة»: one
  /// controller never drives two mounted scrollables, and the gateway keeps
  /// `_scrollControllers[1]` for its own re-tap-to-top.
  final ScrollController _uddaMushafScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    // The in-app announcements — a member-limit decision, a broadcast — show
    // once on the member's next entry: one small read on the first frame, and
    // nothing on a tab switch or a navigation. The shell's own context is
    // inside the Navigator, so the popups have somewhere to go.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // The first session asks for the two device permissions — each behind the
      // app's own reason — before anything else is put on screen, and never
      // again after that. **Then** the invitation question, in that order on
      // purpose: a code is asked for once the member is through the door, not
      // in the way of it. Then the waiting announcements, so two dialogs can
      // never fight over the same frame.
      unawaited(ref.read(readingActivitySyncProvider).syncPending());
      await presentFirstRunPermissionPrompts(context, ref);
      if (mounted) await presentReferralPrompt(context, ref);
      if (mounted) await presentWaitingAnnouncements(context, ref);
      if (mounted) unawaited(presentBadgeCelebrations(context, ref));
    });
    // A tap can be handled before the shell exists (a cold start), so a request
    // that is already waiting is taken here as well as from the listener in
    // [build]. Post-frame, because showing it moves a tab and may write a
    // provider.
    final waiting = ref.read(openTodayProvider);
    if (waiting != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showToday(waiting));
    }
    // The same, for a notice about a suggestion: it opens «رأيك مسموع» rather
    // than a group's wird, so it is a second request, not a second meaning for
    // the first.
    final waitingSuggestion = ref.read(openSuggestionProvider);
    if (waitingSuggestion != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showSuggestion(waitingSuggestion),
      );
    }
    final waitingAdhkar = ref.read(openAdhkarProvider);
    if (waitingAdhkar != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showAdhkar(waitingAdhkar),
      );
    }
    final waitingReports = ref.read(openAdminReportsProvider);
    if (waitingReports != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showAdminReports());
    }
    final waitingDeductions = ref.read(openPointsDeductionsProvider);
    if (waitingDeductions != 0) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showPointsDeductions(),
      );
    }
  }

  /// Shows what the app was asked for: the Today tab, choosing [request]'s
  /// group when the request named one (a tap that named none just opens Today).
  ///
  /// A group the member is not in (a stale notification) must not become their
  /// chosen group: `currentGroupProvider` would ignore it and fall back anyway,
  /// but the stored choice should not be a lie. While the group list has not
  /// loaded yet the request is applied, and resolution falls back if it has to.
  void _showToday(TodayRequest request) {
    if (!mounted) return;
    final groupId = request.groupId;
    if (groupId != null) {
      final groups = ref.read(myGroupsProvider).value;
      final known = groups == null || groups.any((g) => g.id == groupId);
      if (known) {
        unawaited(ref.read(selectedGroupIdProvider.notifier).select(groupId));
      }
    }
    if (_index != 0) {
      setState(() => _index = 0);
      // The page slides to Today; the bar's circle springs after it. A screen
      // that is already up (only the group changed) is not moved.
      unawaited(_pager.goTo(0));
    }
    ref.read(openTodayProvider.notifier).consumed();
  }

  /// Opens the adhkar reading screen for a tapped adhkar reminder.
  ///
  /// The bundled content is local, so this works offline; if it somehow cannot
  /// be read, the landing screen is the honest fallback rather than a dead tap.
  void _showAdhkar(String categoryKey) {
    if (!mounted) return;
    ref.read(openAdhkarProvider.notifier).consumed();
    final category = switch (categoryKey) {
      'morning' => AdhkarCategoryId.morning,
      'evening' => AdhkarCategoryId.evening,
      'sleep' => AdhkarCategoryId.sleep,
      _ => null,
    };
    if (category == null) return;
    unawaited(() async {
      try {
        final content = await AdhkarContent.load();
        if (!mounted) return;
        await openAdhkarCategory(
          context,
          category,
          content: content,
          progress: ref.read(adhkarProgressProvider),
          windowClock: adhkarWindowClockFor(ref.read(prayerControllerProvider)),
        );
      } on Object {
        if (!mounted) return;
        await Navigator.of(context).push(
          KhatwaSubRoute<void>(
            builder: (_) => AdhkarLandingScreen(
              progressService: ref.read(adhkarProgressProvider),
            ),
          ),
        );
      }
    }());
  }

  /// Opens «رأيك مسموع» on [suggestionId].
  ///
  /// A suggestion that has meanwhile been deleted is simply not on the board:
  /// the member still lands where the notice pointed, which is the honest
  /// answer — there is nothing left to show them.
  void _showSuggestion(String suggestionId) {
    if (!mounted) return;
    ref.read(openSuggestionProvider.notifier).consumed();
    _openSuggestions(context, focusId: suggestionId);
  }

  /// Opens the app-admin reports desk for a tapped new-report notice.
  void _showAdminReports() {
    if (!mounted) return;
    ref.read(openAdminReportsProvider.notifier).consumed();
    Navigator.of(context).push(
      KhatwaSubRoute<void>(
        builder: (_) =>
            const AdminDashboardScreen(initialSection: AdminSection.reports),
      ),
    );
  }

  /// Opens «إحصائياتي» on the points source with its deductions detail sheet.
  void _showPointsDeductions() {
    if (!mounted) return;
    Navigator.of(context).push(
      KhatwaSubRoute<void>(
        builder: (_) => const StatisticsScreen(
          initialPointsPeriod: PointsSourcesPeriod.all,
          openDeductionsOnStart: true,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _exitTimer?.cancel();
    _pager.dispose();
    for (final c in _scrollControllers) {
      c.dispose();
    }
    _uddaMushafScrollController.dispose();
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
  /// (`didPop` false). Order: close a toast / FX first, then arm the
  /// exit confirm — a second press within [_exitWindow] exits. There
  /// is no tab history: back never re-walks previously visited tabs,
  /// so it can never loop for ever (that was the old bug).
  void _handleBackInvoked(bool didPop) {
    if (didPop) return;
    if (KhatwaOverlays.blockingVisible.value) {
      // A toast / FX is up: this press only dismisses it.
      _disarmExit();
      KhatwaOverlays.dismissActive();
      return;
    }
    // Root screen, nothing to go back to: arm the exit and toast once.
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
    _disarmExit();
    setState(() => _index = index);
    // The pages and the bar's indicator start on the same frame and finish
    // together — see [kTabArrival].
    unawaited(_pager.goTo(index));
  }

  /// A swipe settled on another tab: the bottom bar follows the pages.
  ///
  /// It also moves with the finger *during* the drag (that is the bar's doing,
  /// through [KhatwaTabController.fingerPage]); this is what keeps the shell's
  /// own idea of the current tab in step, for the tap-on-current-tab behaviour
  /// and the Today red dot.
  void _onPageChanged(int index) {
    if (index == _index) return;
    _disarmExit();
    setState(() => _index = index);
  }

  /// The four tab views, built **once**.
  ///
  /// They live here rather than in `build` on purpose: [KhatwaTabPager] then
  /// hands its pages the very same widget instances, so a rebuild of the shell
  /// (the overlay gate, an index change) never rebuilds a tab's screen — only
  /// its keep-alive wrapper.
  ///
  /// The empty-Today preview (the shell's `showEmptyToday`) is fixed at
  /// construction, so the list never has to be rebuilt for it.
  late final List<Widget> _tabViews = <Widget>[
    WirdScreen(
      scrollController: _scrollControllers[0],
      onOpenProfile: () => _openProfile(context),
      onOpenNotifications: () => _openNotifications(context),
      onOpenSuggestions: () => _openSuggestions(context),
      initialGroups: widget.showEmptyToday ? const [] : null,
      onSwitchToGroups: () => _onTap(2),
    ),
    UddaScreen(
      scrollController: _scrollControllers[1],
      // The existing mushaf screen, unchanged, pushed above the gateway;
      // back returns to «عُدّة» exactly as it was left.
      onOpenMushaf: () => Navigator.of(context).push(
        KhatwaSubRoute<void>(
          builder: (_) =>
              MushafScreen(scrollController: _uddaMushafScrollController),
        ),
      ),
      // The real prayer section (مواقيت الصلاة); back returns to «عُدّة».
      onOpenPrayer: () => Navigator.of(
        context,
      ).push(KhatwaSubRoute<void>(builder: (_) => const PrayerEntryScreen())),
      onOpenAdhkar: () => Navigator.of(context).push(
        KhatwaSubRoute<void>(
          builder: (_) => AdhkarLandingScreen(
            progressService: ref.read(adhkarProgressProvider),
          ),
        ),
      ),
    ),
    GroupsScreen(scrollController: _scrollControllers[2]),
    RankingScreen(scrollController: _scrollControllers[3]),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // A tapped notification asks for Today: taken here whenever the shell is
    // already up (the cold-start case is handled in [initState]).
    ref.listen(openTodayProvider, (_, next) {
      if (next != null) _showToday(next);
    });
    // The same for «رأيك مسموع»: a notice about a suggestion opens that board,
    // not a group's wird.
    ref.listen(openSuggestionProvider, (_, next) {
      if (next == null) return;
      // Opening a sub-screen mid-build would be illegal, so it waits for the
      // frame to end — the request stays alive until then.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showSuggestion(next),
      );
    });
    // A tapped adhkar reminder opens its own category screen.
    ref.listen(openAdhkarProvider, (_, next) {
      if (next == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showAdhkar(next));
    });
    // «عرض التصنيف» from the season announcement switches to the live
    // Ranking tab; the tab resets to all-time points on the request.
    ref.listen<int>(openRankingProvider, (previous, next) {
      if (next <= (previous ?? 0)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onTap(3);
      });
    });
    // A new-report notice for the app administration opens the reports desk.
    ref.listen(openAdminReportsProvider, (_, next) {
      if (next == 0) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showAdminReports());
    });
    // A tapped points-deduction notice opens the points source on deductions.
    ref.listen<int>(openPointsDeductionsProvider, (previous, next) {
      if (next <= (previous ?? 0)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showPointsDeductions();
      });
    });
    // A badge earned in-session (or queued while away) pops as soon as the
    // server read is refreshed by a points/adhkar/page change.
    ref.listen(badgeCelebrationsProvider, (_, next) {
      final pending = next.value;
      if (pending == null || pending.isEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scheduleBadgeCelebrations(context, ref);
      });
    });
    // The Today tab's red dot: true while any of the caller's groups still
    // has a member who has not finished today. This is the same
    // `my_groups_today` read the Today screen already makes (one call for
    // the whole card), so watching it here adds no request.
    final countsToday = ref.watch(groupsTodayProvider).value ?? const [];
    final todayDotVisible = countsToday.any(
      (counts) => counts.doneCount < counts.memberCount,
    );
    // Wave bottom nav (exact copy of the wave test space
    // `shryt-tnql-khtw-lmwj`): 118px bar whose top edge waves
    // around the floating circle, bottom-anchored and connected
    // at the bottom, full width. The tab views keep 122px of
    // bottom padding, so nothing hides under it.
    // The shell is the root route: a back press here must not exit
    // the app abruptly. The PopScope vetoes the pop while a toast /
    // FX is up or while the exit is not yet armed;
    // [_handleBackInvoked] decides what the vetoed press does. A
    // second press within the exit window (canPop true) exits.
    // Pushed sub-screens have their own [KhatwaBackScope], and
    // sheets/dialogs are routes of their own, so back closes them
    // before it ever reaches this scope.
    return ValueListenableBuilder<bool>(
      valueListenable: KhatwaOverlays.blockingVisible,
      builder: (context, blocking, child) {
        return PopScope(
          canPop: !blocking && _exitArmed,
          onPopInvokedWithResult: (didPop, result) =>
              _handleBackInvoked(didPop),
          child: child!,
        );
      },
      child: ConnectivityWatch(
        child: Scaffold(
          body: Stack(
            children: <Widget>[
              // The swipeable pages. The shell is the root route, so this
              // only ever moves while it is the route on top: the reader, a
              // sheet, a dialog or any pushed screen takes the gesture away on
              // its own (see [KhatwaTabPager]). `blocking` adds the app's own
              // overlays — a toast, the success card — so a swipe cannot change
              // the tab under one of them.
              ValueListenableBuilder<bool>(
                valueListenable: KhatwaOverlays.blockingVisible,
                builder: (context, blocking, _) => KhatwaTabPager(
                  controller: _pager,
                  pages: _tabViews,
                  onPageChanged: _onPageChanged,
                  blocking: blocking,
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: KhatwaBottomNav(
                  currentIndex: _index,
                  onTap: _onTap,
                  // While a finger is dragging the pages the circle is placed
                  // where the pages are, instead of springing on its own.
                  dragFraction: _pager.fingerPage,
                  // HTML `.ndot`: the red dot on the Today tab while
                  // any group still has members who have not finished
                  // (see `todayDotVisible` above).
                  todayDotVisible: todayDotVisible,
                  labels: <String>[
                    l10n.today,
                    l10n.udda,
                    l10n.groupsTitle,
                    l10n.ranking,
                  ],
                ),
              ),
            ],
          ),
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

  /// «رأيك مسموع» is a pushed sub-screen, exactly like the profile: the bottom
  /// nav stays out of it, and back returns to Today where it was.
  void _openSuggestions(BuildContext context, {String? focusId}) {
    Navigator.of(context).push(
      KhatwaSubRoute<void>(builder: (_) => SuggestionsScreen(focusId: focusId)),
    );
  }

  void _openNotifications(BuildContext context) {
    // HTML: the bell opens the notifications bottom sheet
    // (openSheet("#notifSheet")), it does not navigate to a screen.
    unawaited(
      NotificationsScreen.show(
        context,
        // Pulling the inbox re-reads it: the sheet is auto-dispose, so this is
        // the same read a reopen makes — one small call, never a poll.
        onRefresh: () async {
          ref.invalidate(myNotificationsProvider);
          try {
            await ref.read(myNotificationsProvider.future);
          } on Object {
            if (!context.mounted) return;
            KhatwaToast.show(
              context,
              title: AppLocalizations.of(context).refreshFailed,
              type: ToastType.error,
            );
          }
        },
      ),
    );
  }
}
