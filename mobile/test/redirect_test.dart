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

  test('a page of the other role switches roles first when the account holds both', () {
    final r = AppRedirect();
    final both = signedIn(roles: ['CANDIDATE', 'REFERRER']);
    final to = Uri.parse(go(r, both, '/referrer/requests')!);
    expect(to.path, Paths.switchRole);
    expect(to.queryParameters, {'to': 'REFERRER', 'next': '/referrer/requests'});
    expect(go(r, both, Paths.switchRole), isNull);
    final refBoth = signedIn(role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER'], status: VerificationStatus.verified);
    expect(Uri.parse(go(r, refBoth, Paths.opportunities)!).queryParameters['to'], 'CANDIDATE');
  });

  test('role homes', () {
    expect(AppRedirect.homeFor(signedIn()), Paths.opportunities);
    expect(AppRedirect.homeFor(signedIn(role: 'REFERRER', status: VerificationStatus.verified)), Paths.referrerRequests);
    expect(AppRedirect.homeFor(signedIn(role: 'REFERRER', status: VerificationStatus.pendingVerification)), Paths.referrerVerification);
    expect(AppRedirect.homeFor(signedIn(role: 'REFERRER')), Paths.referrerRequests, reason: 'unknown status does not gate');
  });

  test('unverified referrer is sent to verification for business pages only', () {
    final r = AppRedirect();
    final s = signedIn(role: 'REFERRER', status: VerificationStatus.unverified);
    expect(go(r, s, Paths.login), Paths.referrerVerification);
    expect(go(r, s, Paths.referrerPost), Paths.referrerVerification);
    expect(go(r, s, Paths.referrerCommissions), Paths.referrerVerification);
    expect(go(r, s, Paths.referrerProfile), isNull);
    expect(go(r, s, Paths.referrerNotifications), isNull);
    expect(go(r, s, Paths.referrerVerification), isNull);
  });

  test('each role stays out of the other role pages', () {
    final r = AppRedirect();
    expect(go(r, signedIn(), Paths.referrerOffers), Paths.opportunities);
    expect(go(r, signedIn(), Paths.referrerVerification), Paths.opportunities);
    final ref = signedIn(role: 'REFERRER', status: VerificationStatus.verified);
    expect(go(r, ref, Paths.candidateProfile), Paths.referrerRequests);
    expect(go(r, ref, Paths.opportunities), Paths.referrerRequests);
    // shared pages
    expect(go(r, ref, '/opportunities/7'), isNull);
    expect(go(r, ref, '/requests/42'), isNull);
    expect(go(r, signedIn(), '/requests/42/chat'), isNull);
  });

  test('/notifications goes to the role tab; admins are web-only', () {
    final r = AppRedirect();
    expect(go(r, signedIn(), Paths.notifications), Paths.candidateNotifications);
    expect(go(r, signedIn(role: 'REFERRER'), Paths.notifications), Paths.referrerNotifications);
    expect(go(r, signedIn(role: 'ADMIN'), Paths.opportunities), Paths.webOnly);
    expect(go(r, signedIn(role: 'ADMIN'), Paths.webOnly), isNull);
  });
}
