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

        // phone verification comes before everything else
        if (!me.phoneVerified) {
          if (loc == Paths.verifyPhone || loc == Paths.settings) return null;
          _remember(uri);
          return Paths.verifyPhone;
        }

        if (loc == Paths.notifications) {
          return me.role == Role.candidate ? Paths.candidateNotifications : Paths.referrerNotifications;
        }

        if (Paths.entry.contains(loc)) {
          final next = pending;
          pending = null;
          return next ?? homeFor(session);
        }

        final candidate = me.role == Role.candidate;
        final wrongRole =
            (loc.startsWith('/candidate/') && !candidate) ||
            (loc.startsWith('/referrer/') && candidate) ||
            (loc == Paths.opportunities && !candidate); // the browse tab lives in the candidate shell
        if (wrongRole) return homeFor(session);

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
