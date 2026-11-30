import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/api/models.dart';
import '../core/auth/session.dart';
import '../core/preferences.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/onboarding_screen.dart';
import '../features/auth/register_screen.dart';
import '../features/candidate/candidate_profile_screen.dart';
import '../features/opportunities/opportunity_detail_screen.dart';
import '../features/opportunities/opportunity_list_screen.dart';
import '../features/referrer/commissions_screen.dart';
import '../features/referrer/incoming_requests_screen.dart';
import '../features/referrer/my_offers_screen.dart';
import '../features/referrer/post_opportunity_screen.dart';
import '../features/referrer/referrer_profile_screen.dart';
import '../features/referrer/verification_screen.dart';
import '../features/requests/request_detail_screen.dart';
import '../features/requests/request_list_screen.dart';
import '../features/common/placeholder_screens.dart';
import '../features/common/role_switch.dart';
import '../features/common/settings_screen.dart';
import '../features/common/splash_screen.dart';
import '../features/common/widgets.dart';
import 'paths.dart';
import 'redirect.dart';
import 'shells.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

GoRoute _soon(String path, String titleKey, {bool settings = false, bool tab = false}) => GoRoute(
  path: path,
  builder: (_, _) => ComingSoonScreen(titleKey: titleKey, showSettings: settings, inShell: tab),
);

StatefulShellBranch _tab(String path, String titleKey, {bool settings = false}) =>
    StatefulShellBranch(routes: [_soon(path, titleKey, settings: settings, tab: true)]);

StatefulShellBranch _page(String path, Widget Function(GoRouterState) build) => StatefulShellBranch(
  routes: [GoRoute(path: path, builder: (_, s) => build(s))],
);

int? _id(GoRouterState s) => int.tryParse(s.pathParameters['id'] ?? '');

/// The routing rules + the deep link waiting for sign-in. Screens may set `pending` to pick
/// where the user lands once the session changes (e.g. after phone verification).
final appRedirectProvider = Provider<AppRedirect>((ref) => AppRedirect());

final routerProvider = Provider<GoRouter>((ref) {
  // re-run the redirect whenever the session or onboarding flag changes
  final refresh = ValueNotifier(0);
  ref
    ..listen(sessionProvider, (_, _) => refresh.value++)
    ..listen(onboardingSeenProvider, (_, _) => refresh.value++);
  final redirect = ref.read(appRedirectProvider);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Paths.splash,
    refreshListenable: refresh,
    redirect: (_, state) => redirect(ref.read(sessionProvider), state.uri, onboardingSeen: ref.read(onboardingSeenProvider)),
    errorBuilder: (_, _) => const _NotFound(),
    routes: [
      GoRoute(path: '/', redirect: (_, _) => Paths.splash),
      GoRoute(path: Paths.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: Paths.onboarding, builder: (_, _) => const OnboardingScreen()),
      GoRoute(path: Paths.login, builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: Paths.register,
        builder: (_, s) => RegisterScreen(
          initialRole: switch (s.uri.queryParameters['role']) {
            'REFERRER' => Role.referrer,
            'CANDIDATE' => Role.candidate,
            _ => null,
          },
        ),
      ),
      GoRoute(
        path: Paths.switchRole,
        builder: (_, s) => SwitchRoleScreen(
          to: switch (s.uri.queryParameters['to']) {
            'REFERRER' => Role.referrer,
            'CANDIDATE' => Role.candidate,
            _ => null,
          },
          next: s.uri.queryParameters['next'] ?? '/',
        ),
      ),
      GoRoute(path: Paths.settings, builder: (_, _) => const SettingsScreen()),
      GoRoute(path: Paths.webOnly, builder: (_, _) => const WebOnlyScreen()),

      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => CandidateShell(shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: Paths.opportunities, builder: (_, _) => const OpportunityListScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: Paths.candidateRequests, builder: (_, _) => const MyRequestsScreen())],
          ),
          _tab(Paths.candidateNotifications, 'notif.title'),
          StatefulShellBranch(
            routes: [GoRoute(path: Paths.candidateProfile, builder: (_, _) => const CandidateProfileScreen())],
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => ReferrerShell(shell),
        branches: [
          _page(Paths.referrerRequests, (_) => const IncomingRequestsScreen()),
          _page(Paths.referrerOffers, (_) => const MyOffersScreen()),
          _page(Paths.referrerPost, (_) => const PostOpportunityScreen()),
          _tab(Paths.referrerNotifications, 'notif.title'),
          _page(Paths.referrerProfile, (_) => const ReferrerProfileScreen()),
        ],
      ),

      // full-screen pages (also the push-notification deep links)
      GoRoute(
        path: '/opportunities/:id',
        redirect: (_, s) => _id(s) == null ? Paths.splash : null,
        builder: (_, s) => OpportunityDetailScreen(id: _id(s)!),
      ),
      GoRoute(
        path: '/requests/:id',
        redirect: (_, s) => _id(s) == null ? Paths.splash : null,
        builder: (_, s) => RequestDetailScreen(id: _id(s)!),
        routes: [
          GoRoute(
            path: 'chat',
            builder: (_, _) => const ComingSoonScreen(titleKey: 'chat.title'),
          ),
        ],
      ),
      GoRoute(path: Paths.referrerVerification, builder: (_, _) => const VerificationScreen()),
      GoRoute(path: Paths.referrerCommissions, builder: (_, _) => const CommissionsScreen()),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

class _NotFound extends ConsumerWidget {
  const _NotFound();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(i18nProvider);
    return Scaffold(
      appBar: AppBar(),
      body: MessageView(
        icon: Icons.explore_off_outlined,
        text: t.t('common.empty'),
        actionLabel: t.t('common.back'),
        onAction: () => context.go(Paths.splash),
      ),
    );
  }
}
