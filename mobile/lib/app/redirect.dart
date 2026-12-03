import '../core/api/models.dart';
import '../core/auth/session.dart';
import 'paths.dart';

/// Pure routing rules (unit-tested). Remembers a deep link opened before sign-in / during start-up
/// and sends the user there once they're signed in.
class AppRedirect {
  String? pending;

  /// [referring]: the app's mode (null = unknown: the old rule picks the home page).
  String? call(SessionState session, Uri uri, {required bool onboardingSeen, bool? referring}) {
    final loc = uri.path;
    switch (session) {
      case SessionLoading():
        if (loc == Paths.splash) return null;
        _remember(uri);
        return Paths.splash;

      case SignedOut():
        if (Paths.guest.contains(loc) || loc == Paths.settings) return null;
        // an email link opened the app while it was starting: it needs no sign-in, so open it now
        final link = pending;
        if (link != null && Paths.emailLinks.contains(Uri.parse(link).path)) {
          pending = null;
          return link;
        }
        _remember(uri);
        return onboardingSeen ? Paths.login : Paths.onboarding;

      case SignedIn(:final me, :final referrerStatus):
        if (me.role == Role.admin) return loc == Paths.webOnly ? null : Paths.webOnly;

        if (loc == Paths.switchRole) return null;

        // older tab paths (e.g. in push links) open the tab that has that page now
        final alias = Paths.aliases[loc];
        if (alias != null) return alias;

        if (Paths.entry.contains(loc)) {
          final next = pending;
          pending = null;
          return next ?? homeFor(session, referring: referring);
        }

        // one app for both sides: no switching. Referrer pages need the referrer side, and some a confirmed company
        // (unknown status, e.g. offline, doesn't gate; the server still checks).
        final referrerPage = loc.startsWith('/referrer/') && loc != Paths.referrerVerification;
        if (referrerPage && !me.holds(Role.referrer)) return homeFor(session, referring: referring);
        final unverified = referrerStatus != null && referrerStatus != VerificationStatus.verified;
        if (unverified && Paths.needsVerifiedReferrer.contains(loc)) return Paths.referrerVerification;
        return null;
    }
  }

  void _remember(Uri uri) {
    final keep = Paths.emailLinks.contains(uri.path) || !Paths.guest.contains(uri.path);
    if (!Paths.entry.contains(uri.path) && keep && uri.path != Paths.settings) {
      pending = uri.toString();
    }
  }

  /// The mode's home: referring starts on the requests to review, job hunting on the jobs. Without a mode:
  /// referrers with a confirmed company start on the requests to review, everyone else on the jobs.
  static String homeFor(SignedIn s, {bool? referring}) => switch (referring) {
    true when s.me.holds(Role.referrer) => Paths.requests,
    false => Paths.opportunities,
    _ => s.me.holds(Role.referrer) && s.referrerStatus == VerificationStatus.verified ? Paths.toReview : Paths.opportunities,
  };
}
