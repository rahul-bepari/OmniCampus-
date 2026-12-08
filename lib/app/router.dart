import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/data/providers.dart';
import '../features/academics/academics_screen.dart';
import '../features/admin/admin_screens.dart';
import '../features/ai_assistant/assistant_screen.dart';
import '../features/authentication/sign_in_screen.dart';
import '../features/campus/campus_screen.dart';
import '../features/community/community_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/messaging/messages_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/petitions/petitions_screens.dart';
import '../features/planner/planner_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/universities/join_screen.dart';
import '../features/universities/select_university_screen.dart';
import '../features/universities/tenant.dart';
import 'shell.dart';

const _publicRoutes = {'/select-university', '/sign-in'};

class _RouterNotifier extends ChangeNotifier {
  _RouterNotifier(this._ref) {
    _ref.listen(sessionProvider, (_, __) => notifyListeners());
    _ref.listen(activeTenantProvider, (_, __) => notifyListeners());
  }
  final Ref _ref;

  String? redirect(BuildContext context, GoRouterState state) {
    final loc = state.matchedLocation;
    if (_ref.read(sessionProvider) == null) {
      return _publicRoutes.contains(loc) ? null : '/select-university';
    }
    final tenant = _ref.read(activeTenantProvider);
    if (tenant.isLoading || tenant.hasError) return loc == '/loading' ? null : '/loading';
    final t = tenant.valueOrNull;
    if (t == null) return loc == '/join' ? null : '/join';
    if (loc == '/loading' || loc == '/join' || _publicRoutes.contains(loc)) return '/home';
    // Client-side guard for UX only; the database enforces the real permission on every request.
    if (loc.startsWith('/admin') && !t.isAdmin) return '/home';
    return null;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final notifier = _RouterNotifier(ref);
  ref.onDispose(notifier.dispose);
  return GoRouter(
    initialLocation: '/home',
    refreshListenable: notifier,
    redirect: notifier.redirect,
    routes: [
      GoRoute(path: '/select-university', builder: (_, __) => const SelectUniversityScreen()),
      GoRoute(path: '/sign-in', builder: (_, s) => SignInScreen(universityId: s.uri.queryParameters['university'])),
      GoRoute(path: '/loading', builder: (_, __) => const LoadingScreen()),
      GoRoute(path: '/join', builder: (_, __) => const JoinScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, __) => const DashboardScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/academics', builder: (_, s) => AcademicsScreen(initialTab: s.uri.queryParameters['tab']))]),
          StatefulShellBranch(routes: [GoRoute(path: '/campus', builder: (_, __) => const CampusScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/community', builder: (_, __) => const CommunityScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen())]),
        ],
      ),
      GoRoute(path: '/assistant', builder: (_, __) => const AssistantScreen()),
      GoRoute(path: '/planner', builder: (_, __) => const PlannerScreen()),
      GoRoute(path: '/messages', builder: (_, __) => const MessagesScreen()),
      GoRoute(path: '/notifications', builder: (_, __) => const NotificationsScreen()),
      GoRoute(path: '/petitions', builder: (_, __) => const PetitionsScreen()),
      GoRoute(path: '/petitions/new', builder: (_, __) => const NewPetitionScreen()),
      GoRoute(path: '/petitions/:id', builder: (_, s) => PetitionDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/admin', builder: (_, __) => const AdminHomeScreen()),
      GoRoute(path: '/admin/announcements', builder: (_, __) => const AdminAnnouncementsScreen()),
      GoRoute(path: '/admin/members', builder: (_, __) => const AdminMembersScreen()),
      GoRoute(path: '/admin/imports', builder: (_, __) => const AdminImportScreen()),
      GoRoute(path: '/admin/audit', builder: (_, __) => const AdminAuditScreen()),
      GoRoute(path: '/admin/settings', builder: (_, __) => const AdminSettingsScreen()),
      GoRoute(path: '/admin/integrations', builder: (_, __) => const AdminIntegrationsScreen()),
    ],
  );
});
