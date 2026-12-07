import 'package:go_router/go_router.dart';

import '../../ui/screens/groups/groups_screen.dart';
import '../../ui/screens/login/login_screen.dart';
import '../../ui/screens/profile/profile_screen.dart';
import '../../ui/screens/wird/wird_screen.dart';

/// Route table. Screens are thin; they call the logic layer only.
final appRouter = GoRouter(
  initialLocation: '/login',
  routes: [
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    GoRoute(path: '/groups', builder: (context, state) => const GroupsScreen()),
    GoRoute(
      path: '/groups/:groupId/wird',
      builder: (context, state) =>
          WirdScreen(groupId: state.pathParameters['groupId']!),
    ),
    GoRoute(
      path: '/profile',
      builder: (context, state) => const ProfileScreen(),
    ),
  ],
);
