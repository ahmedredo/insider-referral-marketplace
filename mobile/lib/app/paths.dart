/// Every app path. Push `data.link` values from the backend (/requests/42, /requests/42/chat,
/// /opportunities/7, /referrer/commissions, /referrer/verification, /referrer/profile) are valid paths here.
abstract final class Paths {
  static const splash = '/splash';
  static const onboarding = '/onboarding';
  static const login = '/login';
  static const register = '/register';
  static const settings = '/settings';
  static const privacy = '/settings/privacy';

  /// "Your messages": what you sent from Settings (problems, suggestions) and our replies; the reply alert opens it.
  static const myMessages = '/settings/messages';

  // password and email links (the same paths as the website's emailed links: /reset-password?token=…)
  static const forgotPassword = '/forgot-password';
  static const resetPassword = '/reset-password';
  static const verifyEmail = '/verify-email';

  /// The two sign-up steps (email, LinkedIn), each with its own status.
  static const account = '/account';
  static const accountWelcome = '/account?welcome=1';

  /// "What's your line of work?" (main job categories). [welcomeCategories]: right after sign-up, then [next].
  static const categories = '/categories';
  static String welcomeCategories(String next) => Uri(path: categories, queryParameters: {'welcome': '1', 'next': next}).toString();
  static const changePassword = '/account/password';
  static const webOnly = '/web-only';

  /// `/switch-role?to=REFERRER&next=/referrer/requests`: switches the role, then opens `next`.
  static const switchRole = '/switch-role';
  static String switchTo(String role, String next) => Uri(path: switchRole, queryParameters: {'to': role, 'next': next}).toString();

  // the tabs (one app for job seekers and referrers, nothing to switch)
  static const opportunities = '/opportunities';
  static const requests = '/requests';
  static const toReview = '/requests?tab=review';
  static const referrerOffers = '/referrer/offers';
  static const notifications = '/notifications';
  static const profile = '/profile';

  // older paths (push links, earlier versions): redirected to the tabs above
  static const candidateRequests = '/candidate/requests';
  static const candidateNotifications = '/candidate/notifications';
  static const candidateProfile = '/candidate/profile';
  static const referrerRequests = '/referrer/requests';
  static const referrerNotifications = '/referrer/notifications';

  // full-screen pages
  static const referrerPost = '/referrer/post';
  static const referrerProfile = '/referrer/profile';
  static const referrerVerification = '/referrer/verification';
  static const referrerCommissions = '/referrer/commissions';
  static String opportunity(int id) => '/opportunities/$id';
  static String request(int id) => '/requests/$id';
  static String requestChat(int id) => '/requests/$id/chat';

  /// The old chat inbox; opens the Requests tab now.
  static const chats = '/chats';

  /// Screens reachable without an account.
  static const guest = {onboarding, login, register, forgotPassword, resetPassword, verifyEmail};

  /// Pages the links in our emails open (app links / universal links on the website's domain).
  static const emailLinks = {resetPassword, verifyEmail};

  /// Where a signed-in user is sent away from.
  static const entry = {'/', splash, onboarding, login, register, webOnly};

  /// Referrer pages that need a confirmed company (the tabs show a note instead: VerifiedGate).
  static const needsVerifiedReferrer = {referrerPost, referrerCommissions};

  /// Older tab paths -> the tab that has that page now.
  static const aliases = {
    candidateRequests: requests,
    referrerRequests: toReview,
    candidateNotifications: notifications,
    referrerNotifications: notifications,
    candidateProfile: profile,
    // the Messages page is gone: chats live in each job and request now
    chats: requests,
  };
}
