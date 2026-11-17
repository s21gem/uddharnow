import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/auth_screens.dart';
import '../features/citizen/home_map_screen.dart';
import '../features/citizen/my_reports_screen.dart';
import '../features/citizen/report_form_screen.dart';
import '../features/citizen/safe_route_screen.dart';
import '../features/dispatcher/command_screen.dart';
import '../features/responder/mission_screen.dart';
import 'providers.dart';

String homeFor(String role) => switch (role) {
      'DISPATCHER' => '/command',
      'RESPONDER' => '/mission',
      _ => '/',
    };

/// Screens each role may open (guests: public pages only).
bool _allowed(String? role, String location) {
  const public = {'/', '/login', '/register', '/report', '/route', '/settings'};
  return switch (role) {
    null => public.contains(location),
    'DISPATCHER' => location.startsWith('/command') || location == '/settings',
    'RESPONDER' => location.startsWith('/mission') || location == '/route' || location == '/settings',
    _ => !location.startsWith('/command') && !location.startsWith('/mission') && location != '/login' && location != '/register',
  };
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final role = ref.read(sessionProvider)?.user.role;
      final location = state.matchedLocation;
      if (_allowed(role, location)) return null;
      return role == null ? '/login' : homeFor(role);
    },
    routes: [
      GoRoute(path: '/', builder: (_, _) => const HomeMapScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, _) => const LoginScreen(register: true)),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/report', builder: (_, _) => const ReportFormScreen()),
      GoRoute(path: '/route', builder: (_, _) => const SafeRouteScreen()),
      GoRoute(path: '/my-reports', builder: (_, _) => const MyReportsScreen()),
      GoRoute(path: '/my-reports/:id', builder: (_, state) => ReportDetailScreen(state.pathParameters['id']!)),
      GoRoute(path: '/mission', builder: (_, _) => const MissionScreen()),
      GoRoute(path: '/command', builder: (_, _) => const CommandCenterScreen()),
    ],
  );
});
