import 'package:go_router/go_router.dart';
import 'package:khatwa/ui/screens/home/home_shell.dart';
import 'package:khatwa/ui/screens/login/login_screen.dart';
import 'package:khatwa/ui/screens/mushaf/mushaf_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Root navigator key so app-level dialogs (e.g. updates) can present above
/// the router from outside the widget tree.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// Route table. The app is one shell (the design's view stack lives inside it)
/// plus the immersive mushaf reader.
final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/login',
  routes: <RouteBase>[
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    GoRoute(path: '/', builder: (context, state) => const HomeShell()),
    GoRoute(
      path: '/read/:page',
      builder: (context, state) => MushafScreen(
        initialPage: int.tryParse(state.pathParameters['page'] ?? '') ?? 1,
      ),
    ),
  ],
);
