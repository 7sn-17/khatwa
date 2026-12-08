import 'package:go_router/go_router.dart';
import 'package:khatwa/ui/screens/group/group_screen.dart';
import 'package:khatwa/ui/screens/groups/groups_screen.dart';
import 'package:khatwa/ui/screens/login/login_screen.dart';
import 'package:khatwa/ui/screens/mushaf/mushaf_screen.dart';
import 'package:khatwa/ui/screens/profile/profile_screen.dart';
import 'package:khatwa/ui/screens/wird/wird_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Root navigator key so app-level dialogs (e.g. updates) can present above
/// the router from outside the widget tree.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// Route table. Screens are thin and call the logic layer only.
final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/login',
  routes: [
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    GoRoute(path: '/groups', builder: (context, state) => const GroupsScreen()),
    GoRoute(
      path: '/groups/:groupId',
      builder: (context, state) =>
          GroupScreen(groupId: state.pathParameters['groupId']!),
    ),
    GoRoute(
      path: '/groups/:groupId/wird',
      builder: (context, state) =>
          WirdScreen(groupId: state.pathParameters['groupId']!),
    ),
    GoRoute(
      path: '/read/:page',
      builder: (context, state) => MushafScreen(
        initialPage: int.tryParse(state.pathParameters['page'] ?? '') ?? 1,
      ),
    ),
    GoRoute(
      path: '/profile',
      builder: (context, state) => const ProfileScreen(),
    ),
  ],
);
