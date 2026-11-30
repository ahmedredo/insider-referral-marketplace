/// Every app path. Push `data.link` values from the backend (/requests/42, /requests/42/chat,
/// /opportunities/7, /referrer/commissions, /referrer/verification, /referrer/profile) are valid paths here.
abstract final class Paths {
  static const splash = '/splash';
  static const onboarding = '/onboarding';
  static const login = '/login';
  static const register = '/register';
  static const settings = '/settings';
  static const webOnly = '/web-only';

  /// `/switch-role?to=REFERRER&next=/referrer/requests`: switches the role, then opens `next`.
  static const switchRole = '/switch-role';
  static String switchTo(String role, String next) => Uri(path: switchRole, queryParameters: {'to': role, 'next': next}).toString();

  /// Alias, redirected to the role's notifications tab.
  static const notifications = '/notifications';

  // candidate tabs
  static const opportunities = '/opportunities';
  static const candidateRequests = '/candidate/requests';
  static const candidateNotifications = '/candidate/notifications';
  static const candidateProfile = '/candidate/profile';

  // referrer tabs
  static const referrerRequests = '/referrer/requests';
  static const referrerOffers = '/referrer/offers';
  static const referrerPost = '/referrer/post';
  static const referrerNotifications = '/referrer/notifications';
  static const referrerProfile = '/referrer/profile';

  // full-screen pages
  static const referrerVerification = '/referrer/verification';
  static const referrerCommissions = '/referrer/commissions';
  static String opportunity(int id) => '/opportunities/$id';
  static String request(int id) => '/requests/$id';
  static String requestChat(int id) => '/requests/$id/chat';

  /// Screens reachable without an account.
  static const guest = {onboarding, login, register};

  /// Where a signed-in user is sent away from.
  static const entry = {'/', splash, onboarding, login, register, webOnly};

  /// Referrer pages that need a verified profile.
  static const needsVerifiedReferrer = {referrerRequests, referrerOffers, referrerPost, referrerCommissions};
}
