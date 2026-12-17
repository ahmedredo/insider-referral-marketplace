import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_mode.dart';
import '../core/api/models.dart';
import '../core/auth/session.dart';
import '../core/preferences.dart';
import '../features/auth/account_screens.dart';
import '../features/common/categories.dart';
import '../features/chat/chat_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/onboarding_screen.dart';
import '../features/auth/register_screen.dart';
import '../features/requests/requests_tab.dart';
import '../features/referrer/verified_gate.dart';
import '../features/opportunities/opportunity_detail_screen.dart';
import '../features/opportunities/opportunity_list_screen.dart';
import '../features/referrer/commissions_screen.dart';
import '../features/referrer/my_offers_screen.dart';
import '../features/referrer/post_opportunity_screen.dart';
import '../features/referrer/referrer_profile_screen.dart';
import '../features/referrer/verification_screen.dart';
import '../features/requests/request_detail_screen.dart';
import '../features/common/my_messages_screen.dart';
import '../features/common/placeholder_screens.dart';
import '../features/common/profile_tab.dart';
import '../features/common/role_switch.dart';
import '../features/common/settings_screen.dart';
import '../features/common/side_theme.dart';
import '../features/referrer/privacy_screen.dart';
import '../features/common/splash_screen.dart';
import '../features/common/widgets.dart';
import 'paths.dart';
import 'redirect.dart';
import '../features/notifications/notifications_screen.dart';
import 'shells.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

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
    redirect: (_, state) =>
        redirect(ref.read(sessionProvider), state.uri, onboardingSeen: ref.read(onboardingSeenProvider), referring: _referring(ref)),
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
      GoRoute(path: Paths.forgotPassword, builder: (_, _) => const ForgotPasswordScreen()),
      GoRoute(
        path: Paths.resetPassword,
        builder: (_, s) => ResetPasswordScreen(token: s.uri.queryParameters['token']),
      ),
      GoRoute(
        path: Paths.verifyEmail,
        builder: (_, s) => VerifyEmailScreen(token: s.uri.queryParameters['token']),
      ),
      GoRoute(
        path: Paths.account,
        builder: (_, s) => AccountSetupScreen(welcome: s.uri.queryParameters.containsKey('welcome')),
        routes: [GoRoute(path: 'password', builder: (_, _) => const ChangePasswordScreen())],
      ),
      GoRoute(
        path: Paths.settings,
        builder: (_, _) => const SettingsScreen(),
        routes: [
          GoRoute(path: 'privacy', builder: (_, _) => const PrivacyScreen()),
          GoRoute(path: 'messages', builder: (_, _) => const MyMessagesScreen()),
        ],
      ),
      GoRoute(path: Paths.webOnly, builder: (_, _) => const WebOnlyScreen()),

      // one app for job seekers and referrers: Jobs · Requests · My posts (referrers) · Alerts · Profile
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: Paths.opportunities, builder: (_, _) => const OpportunityListScreen())],
          ),
          _page(Paths.requests, (s) => RequestsTab(initialTab: s.uri.queryParameters['tab'])),
          _page(Paths.referrerOffers, (_) => const VerifiedGateScaffold(child: MyOffersScreen())),
          _page(Paths.notifications, (_) => const NotificationsScreen()),
          _page(Paths.profile, (_) => const ProfileTab()),
        ],
      ),
      // older tab paths (push links, earlier versions): the redirect sends them to the tab above
      for (final old in Paths.aliases.keys) GoRoute(path: old, redirect: (_, _) => Paths.aliases[old]),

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
            builder: (_, s) => Consumer(
              // the chat takes the colour of my side on this request, like the request page
              builder: (_, ref, child) => SideTheme(
                referring: ref.watch(requestDetailProvider(_id(s)!)).valueOrNull?.viewedAsReferrer ??
                    (ref.watch(appModeProvider) == AppMode.referring),
                child: child!,
              ),
              child: ChatScreen(requestId: _id(s)!),
            ),
          ),
        ],
      ),
      GoRoute(
        path: Paths.categories,
        builder: (_, s) => CategoriesScreen(
          welcome: s.uri.queryParameters.containsKey('welcome'),
          next: s.uri.queryParameters['next'],
        ),
      ),
      GoRoute(path: Paths.referrerVerification, builder: (_, _) => const VerificationScreen()),
      GoRoute(path: Paths.referrerProfile, builder: (_, _) => const ReferrerProfileScreen()),
      GoRoute(path: Paths.referrerPost, builder: (_, _) => const PostOpportunityScreen()),
      GoRoute(path: Paths.referrerCommissions, builder: (_, _) => const CommissionsScreen()),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

/// The app's mode, or null while signed out / loading (the mode needs the signed-in user).
bool? _referring(Ref ref) => ref.read(sessionProvider) is SignedIn ? ref.read(appModeProvider) == AppMode.referring : null;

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
