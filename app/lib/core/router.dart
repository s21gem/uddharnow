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
import '../models/models.dart';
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
    _ =>
      !location.startsWith('/command') &&
          !location.startsWith('/mission') &&
          location != '/login' &&
          location != '/register',
  };
}

/// Fade and slight slide between pages (off when "reduce motion" is on).
Page<void> _page(GoRouterState state, Widget child) => CustomTransitionPage<void>(
  key: state.pageKey,
  child: child,
  transitionDuration: const Duration(milliseconds: 280),
  reverseTransitionDuration: const Duration(milliseconds: 200),
  transitionsBuilder: (context, animation, secondary, child) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.025), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  },
);

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  GoRoute route(String path, Widget Function(GoRouterState) build) =>
      GoRoute(path: path, pageBuilder: (_, state) => _page(state, build(state)));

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
      route('/', (_) => const HomeMapScreen()),
      route('/login', (_) => const LoginScreen()),
      route('/register', (_) => const LoginScreen(register: true)),
      route('/settings', (_) => const SettingsScreen()),
      route('/report', (_) => const ReportFormScreen()),
      route('/route', (state) => SafeRouteScreen(destination: state.extra is Place ? state.extra as Place : null)),
      route('/my-reports', (_) => const MyReportsScreen()),
      route('/my-reports/:id', (state) => ReportDetailScreen(state.pathParameters['id']!)),
      route('/mission', (_) => const MissionScreen()),
      route('/command', (_) => const CommandCenterScreen()),
    ],
  );
});
