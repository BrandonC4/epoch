import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/widgets/widgets.dart';
import '../features/auth/auth_screens.dart';
import '../features/auth/session.dart';
import '../features/civilization/facilities_screen.dart';
import '../features/civilization/home_screen.dart';
import '../features/civilization/research_screen.dart';
import '../features/exchange/exchange_screen.dart';
import '../features/identity/civilization_profile_screen.dart';
import '../features/identity/history_screen.dart';
import '../features/identity/profile_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/onboarding/onboarding_screens.dart';
import '../features/settings/guidelines_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/signal/compose_screen.dart';
import '../features/signal/search_screen.dart';
import '../features/signal/signal_screen.dart';
import '../features/signal/thread_screen.dart';
import '../features/universe/universe_screen.dart';
import 'shell.dart';

final _root = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  final router = GoRouter(
    navigatorKey: _root,
    initialLocation: '/start',
    refreshListenable: refresh,
    redirect: (context, state) => redirectFor(ref.read(sessionProvider), state.matchedLocation),
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(),
      body: MessageView(title: 'Nothing here', body: 'That page does not exist.', action: 'Go home', onAction: () => context.go('/home')),
    ),
    routes: [
      GoRoute(path: '/start', builder: (_, _) => const StartScreen()),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen(), routes: [
        GoRoute(path: 'register', builder: (_, _) => const RegisterScreen()),
        GoRoute(path: 'sign-in', builder: (_, _) => const SignInScreen()),
        GoRoute(path: 'recover', builder: (_, _) => const RecoverScreen()),
        GoRoute(path: 'verify', builder: (_, s) => VerifyScreen(email: s.extra as String? ?? '')),
      ]),
      GoRoute(path: '/guidelines', builder: (_, _) => const GuidelinesScreen()),
      GoRoute(path: '/onboarding/identity', builder: (_, _) => const IdentityStep()),
      GoRoute(path: '/onboarding/planet', builder: (_, _) => const PlanetStep()),
      GoRoute(path: '/onboarding/civilization', builder: (_, _) => const CivilizationStep()),
      GoRoute(path: '/begin', builder: (_, _) => const FirstFacilityStep()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => Shell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/home', builder: (_, _) => const ReselectToTop(0, child: HomeScreen()), routes: [
              GoRoute(path: 'infrastructure', builder: (_, _) => const FacilitiesScreen()),
              GoRoute(path: 'research', builder: (_, _) => const ResearchScreen()),
            ]),
          ]),
          StatefulShellBranch(routes: [GoRoute(path: '/universe', builder: (_, _) => const UniverseScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/signal', builder: (_, _) => const SignalScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/exchange', builder: (_, _) => const ReselectToTop(3, child: ExchangeScreen()))]),
          StatefulShellBranch(routes: [GoRoute(path: '/identity', builder: (_, _) => const ReselectToTop(4, child: OwnProfileScreen()))]),
        ],
      ),
      GoRoute(path: '/post/:id', builder: (_, s) => ThreadScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/person/:username', builder: (_, s) => ProfileScreen(username: s.pathParameters['username']!)),
      GoRoute(path: '/civilization/:id', builder: (_, s) => CivilizationProfileScreen(id: s.pathParameters['id']!)),
      GoRoute(
          path: '/history/:kind/:id',
          builder: (_, s) => HistoryScreen(subjectKind: s.pathParameters['kind']!, subjectId: s.pathParameters['id']!)),
      GoRoute(path: '/tag/:tag', builder: (_, s) => TagScreen(tag: s.pathParameters['tag']!)),
      GoRoute(path: '/search', builder: (_, _) => const SearchScreen()),
      GoRoute(path: '/saved', builder: (_, _) => const SavedScreen()),
      GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
      GoRoute(
          path: '/compose',
          pageBuilder: (_, s) => MaterialPage(fullscreenDialog: true, child: ComposeScreen(args: s.extra as ComposeArgs? ?? const ComposeArgs()))),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen(), routes: [
        GoRoute(path: 'profile', builder: (_, _) => const EditProfileScreen()),
        GoRoute(path: 'blocked', builder: (_, _) => const BlockedScreen()),
        GoRoute(path: 'delete', builder: (_, _) => const DeleteAccountScreen()),
      ]),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// The server decides which stage a session is at; this only maps a stage to a place.
String? redirectFor(AsyncValue<Session> session, String at) {
  final value = session.value;
  if (value == null) return at == '/start' ? null : '/start';
  final needed = switch (value.stage) {
    Stage.signedOut => '/welcome',
    Stage.identity => '/onboarding/identity',
    Stage.planet => '/onboarding/planet',
    Stage.civilization => '/onboarding/civilization',
    Stage.active => null,
  };
  if (at == '/guidelines') return null;
  if (needed != null) return at.startsWith(needed) ? null : needed;
  if (at.startsWith('/onboarding/civilization')) return '/begin';
  if (at == '/start' || at.startsWith('/welcome') || at.startsWith('/onboarding')) return '/home';
  return null;
}
