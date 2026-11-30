import '../core/api/models.dart';
import '../core/auth/session.dart';
import 'paths.dart';

/// Pure routing rules (unit-tested). Remembers a deep link opened before sign-in / during start-up
/// and sends the user there once they're signed in.
class AppRedirect {
  String? pending;

  String? call(SessionState session, Uri uri, {required bool onboardingSeen}) {
    final loc = uri.path;
    switch (session) {
      case SessionLoading():
        if (loc == Paths.splash) return null;
        _remember(uri);
        return Paths.splash;

      case SignedOut():
        if (Paths.guest.contains(loc) || loc == Paths.settings) return null;
        _remember(uri);
        return onboardingSeen ? Paths.login : Paths.onboarding;

      case SignedIn(:final me, :final referrerStatus):
        if (me.role == Role.admin) return loc == Paths.webOnly ? null : Paths.webOnly;

        if (loc == Paths.switchRole) return null;

        if (loc == Paths.notifications) {
          return me.role == Role.candidate ? Paths.candidateNotifications : Paths.referrerNotifications;
        }

        if (Paths.entry.contains(loc)) {
          final next = pending;
          pending = null;
          return next ?? homeFor(session);
        }

        // a page of the other role (e.g. a notification link): switch to that role first if the account
        // holds it, otherwise go home
        final candidate = me.role == Role.candidate;
        final needs = loc.startsWith('/candidate/') || loc == Paths.opportunities
            ? Role.candidate
            : loc.startsWith('/referrer/')
            ? Role.referrer
            : null;
        if (needs != null && needs != me.role) {
          return me.holds(needs) ? Paths.switchTo(needs.wire, uri.toString()) : homeFor(session);
        }

        // unknown status (offline) doesn't gate; the server still enforces it
        final unverified = referrerStatus != null && referrerStatus != VerificationStatus.verified;
        if (!candidate && unverified && Paths.needsVerifiedReferrer.contains(loc)) return Paths.referrerVerification;
        return null;
    }
  }

  void _remember(Uri uri) {
    if (!Paths.entry.contains(uri.path) && !Paths.guest.contains(uri.path) && uri.path != Paths.settings) {
      pending = uri.toString();
    }
  }

  static String homeFor(SignedIn s) {
    if (s.role == Role.candidate) return Paths.opportunities;
    final unverified = s.referrerStatus != null && s.referrerStatus != VerificationStatus.verified;
    return unverified ? Paths.referrerVerification : Paths.referrerRequests;
  }
}
