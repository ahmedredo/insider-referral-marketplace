import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/paths.dart';
import 'package:insider_referral/app/redirect.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/auth/session.dart';

import 'support/fakes.dart';

SignedIn signedIn({String role = 'CANDIDATE', List<String>? roles, VerificationStatus? status}) => SignedIn(
  Me.fromJson(meJson(role: role, roles: roles)),
  referrerStatus: status,
);

void main() {
  String? go(AppRedirect r, SessionState s, String path, {bool seen = true}) => r(s, Uri.parse(path), onboardingSeen: seen);

  test('start-up waits on the splash and keeps the deep link for later', () {
    final r = AppRedirect();
    expect(go(r, const SessionLoading(), '/requests/42/chat'), Paths.splash);
    expect(go(r, signedIn(), Paths.splash), '/requests/42/chat');
    expect(r.pending, isNull);
  });

  test('an email link that opened the app during start-up is kept, signed in or not', () {
    final r = AppRedirect();
    expect(go(r, const SessionLoading(), '/reset-password?token=abc'), Paths.splash);
    expect(go(r, const SignedOut(), Paths.splash), '/reset-password?token=abc', reason: 'no sign-in needed');
    expect(go(r, const SignedOut(), '/reset-password?token=abc'), isNull);
    expect(r.pending, isNull);

    expect(go(r, const SessionLoading(), '/verify-email?token=xyz'), Paths.splash);
    expect(go(r, signedIn(), Paths.splash), '/verify-email?token=xyz');
    expect(go(r, signedIn(), '/verify-email?token=xyz'), isNull);
  });

  test('signed out: onboarding first time, login afterwards; deep link survives sign-in', () {
    final r = AppRedirect();
    expect(go(r, const SignedOut(), '/opportunities/7', seen: false), Paths.onboarding);
    expect(go(r, const SignedOut(), Paths.login), isNull);
    expect(go(r, const SignedOut(), Paths.candidateProfile), Paths.login);
    expect(go(r, signedIn(), Paths.login), Paths.candidateProfile);
  });

  test('no phone step any more: signed in goes straight to the role home', () {
    final r = AppRedirect();
    expect(go(r, signedIn(), Paths.login), Paths.opportunities);
    expect(go(r, signedIn(), '/verify-phone'), isNull, reason: 'old route is simply unknown (not found page)');
  });

  test('one app: no switching; referrer pages need the referrer side', () {
    final r = AppRedirect();
    final both = signedIn(roles: ['CANDIDATE', 'REFERRER'], status: VerificationStatus.verified);
    expect(go(r, both, Paths.referrerOffers), isNull, reason: 'a job seeker who refers opens My posts as is');
    expect(go(r, both, Paths.opportunities), isNull);
    expect(go(r, both, Paths.referrerProfile), isNull);
    // a job seeker who doesn't refer stays out of referrer pages
    expect(go(r, signedIn(), Paths.referrerOffers), Paths.opportunities);
    expect(go(r, signedIn(), Paths.referrerProfile), Paths.opportunities);
    // shared pages
    expect(go(r, both, '/opportunities/7'), isNull);
    expect(go(r, both, '/requests/42'), isNull);
    expect(go(r, signedIn(), '/requests/42/chat'), isNull);
  });

  test('homes: referrers with a confirmed company start on the requests to review, everyone else on the jobs', () {
    expect(AppRedirect.homeFor(signedIn()), Paths.opportunities);
    expect(AppRedirect.homeFor(signedIn(role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER'], status: VerificationStatus.verified)),
        Paths.toReview);
    expect(
      AppRedirect.homeFor(signedIn(role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER'], status: VerificationStatus.pendingVerification)),
      Paths.opportunities,
      reason: 'they can look for jobs while the company is checked',
    );
  });

  test('company not confirmed yet: posting and commissions go to the code; the tabs stay open', () {
    final r = AppRedirect();
    final s = signedIn(role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER'], status: VerificationStatus.unverified);
    expect(go(r, s, Paths.referrerPost), Paths.referrerVerification);
    expect(go(r, s, Paths.referrerCommissions), Paths.referrerVerification);
    expect(go(r, s, Paths.referrerOffers), isNull, reason: 'the tab shows a note instead');
    expect(go(r, s, Paths.requests), isNull);
    expect(go(r, s, Paths.referrerVerification), isNull);
    expect(go(r, s, Paths.referrerProfile), isNull);
  });

  test('older paths open the new tabs; admins are web-only', () {
    final r = AppRedirect();
    expect(go(r, signedIn(), Paths.candidateRequests), Paths.requests);
    expect(go(r, signedIn(), Paths.referrerRequests), Paths.toReview);
    expect(go(r, signedIn(), Paths.candidateNotifications), Paths.notifications);
    expect(go(r, signedIn(), Paths.referrerNotifications), Paths.notifications);
    expect(go(r, signedIn(), Paths.candidateProfile), Paths.profile);
    expect(go(r, signedIn(), Paths.notifications), isNull);
    expect(go(r, signedIn(role: 'ADMIN'), Paths.opportunities), Paths.webOnly);
    expect(go(r, signedIn(role: 'ADMIN'), Paths.webOnly), isNull);
  });
}
