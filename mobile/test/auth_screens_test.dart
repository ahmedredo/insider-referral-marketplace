import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/auth/google_auth.dart';
import 'package:insider_referral/core/auth/session.dart';
import 'package:insider_referral/core/auth/token_store.dart';
import 'package:insider_referral/core/preferences.dart';

import 'support/app_harness.dart';
import 'support/fakes.dart';

String loc(dynamic c) => c.read(routerProvider).routerDelegate.currentConfiguration.uri.path as String;

void main() {
  testWidgets('onboarding: three slides, ends on sign up, never shown again', (tester) async {
    final c = await pumpApp(tester, adapter: FakeAdapter((o) async => (404, null)), onboardingSeen: false);
    expect(find.text(en.t('app.slogan')), findsOneWidget);

    await tester.tap(find.text(en.t('common.next')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.onb.s2.title')), findsOneWidget);
    await tester.tap(find.text(en.t('common.next')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.onb.s3.title')), findsOneWidget);

    await tester.tap(find.text(en.t('nav.register')));
    await tester.pumpAndSettle();
    expect(loc(c), '/register');
    expect(c.read(sharedPrefsProvider).getBool('onboardingSeen'), isTrue);
  });

  testWidgets('Google: a config call that failed (offline at start) is asked again on tap, not shown as "not available"',
      (tester) async {
    var configCalls = 0;
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/google/config')) {
        configCalls++;
        if (configCalls == 1) throw DioException.connectionError(requestOptions: o, reason: 'offline');
        return (200, {'clientId': 'dev'});
      }
      return (404, null);
    });
    final c = await pumpApp(tester, adapter: adapter);
    expect(loc(c), '/login');

    await tester.tap(find.text(en.t('m.auth.google')));
    await tester.pump(); // the sheet's text field has a blinking cursor, so it never "settles"
    await tester.pump(const Duration(milliseconds: 500));
    expect(configCalls, 2, reason: 'the failed answer is not kept');
    expect(find.text(en.t('err.GOOGLE_DISABLED')), findsNothing);
    expect(find.text(en.t('auth.dev.note')), findsOneWidget, reason: 'the sign-in sheet opens');
  });

  testWidgets('Google: still offline on tap shows the connection error, not "not available"', (tester) async {
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/google/config')) throw DioException.connectionError(requestOptions: o, reason: 'offline');
      return (404, null);
    });
    await pumpApp(tester, adapter: adapter);
    await tester.tap(find.text(en.t('m.auth.google')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.GOOGLE_DISABLED')), findsNothing);
  });

  testWidgets('login: Continue with Google signs a known account in; no username or password', (tester) async {
    final google = FakeGoogle(const SignInIdentity(idToken: 'tok-sara', email: 'sara@gmail.com', name: 'Sara Ali'));
    Map<dynamic, dynamic>? sent;
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/google')) {
        sent = o.data as Map;
        return (200, tokens('a1', 'r1'));
      }
      if (o.path.endsWith('/opportunities')) return (200, {'content': [], 'totalElements': 0, 'totalPages': 0, 'number': 0, 'size': 20});
      return (404, null);
    });
    final store = MemoryTokenStore();
    final c = await pumpApp(tester, adapter: adapter, store: store, overrides: [googleAuthProvider.overrideWithValue(google)]);
    expect(loc(c), '/login');
    expect(find.byType(TextField), findsNothing, reason: 'Google only: nothing to type');

    await tester.tap(find.text(en.t('m.auth.google')));
    await tester.pumpAndSettle();
    expect(sent, {'idToken': 'tok-sara'});
    expect(loc(c), '/opportunities');
    expect(store.refreshToken, 'r1');
  });

  testWidgets('login with a new Google account goes to sign-up, already signed in with Google', (tester) async {
    final google = FakeGoogle(const SignInIdentity(idToken: 'tok-new', email: 'new@gmail.com', name: 'New Person'));
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/google')) return (404, {'code': 'GOOGLE_SIGNUP_REQUIRED', 'message': 'Finish'});
      return (404, null);
    });
    final c = await pumpApp(tester, adapter: adapter, overrides: [googleAuthProvider.overrideWithValue(google)]);
    await tester.tap(find.text(en.t('m.auth.google')));
    await tester.pumpAndSettle();
    expect(loc(c), '/register');
    expect(find.text(en.t('signup.googleAs', {'email': 'new@gmail.com'})), findsOneWidget);
  });

  testWidgets('sign up to look for a job: choose, Google, about you -> CV links on the profile', (tester) async {
    final google = FakeGoogle(const SignInIdentity(idToken: 'tok-new', email: 'mona@gmail.com', name: 'Mona Ali'));
    final sent = <Map<dynamic, dynamic>>[];
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/google')) {
        sent.add(o.data as Map);
        if (sent.length == 1) return (404, {'code': 'GOOGLE_SIGNUP_REQUIRED', 'message': 'Finish'});
        return (201, tokens('a1', 'r1'));
      }
      return (404, null);
    });
    final c = await pumpApp(tester, adapter: adapter, overrides: [googleAuthProvider.overrideWithValue(google)]);
    c.read(routerProvider).go('/register');
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.t('m.auth.google')));
    await tester.pumpAndSettle();
    expect(google.picks, 0, reason: 'choose what you want to do first');

    await tester.tap(find.text(en.t('signup.lookForJob')));
    await tester.pump();
    await tester.tap(find.text(en.t('m.auth.google')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('signup.aboutYou')), findsOneWidget);
    expect(find.text(en.t('signup.whereYouWork')), findsNothing, reason: 'only referrers say where they work');
    expect(tester.widget<TextField>(field(en.t('auth.fullName'))).controller!.text, 'Mona Ali', reason: 'from Google');

    await tester.enterText(field(en.t('auth.linkedin')), 'https://www.linkedin.com/in/mona');
    await tester.tap(find.text(en.t('signup.create')));
    await tester.pumpAndSettle();

    expect(sent.last, {
      'idToken': 'tok-new',
      'role': 'CANDIDATE',
      'fullName': 'Mona Ali',
      'linkedinUrl': 'https://www.linkedin.com/in/mona',
    });
    expect(loc(c), '/categories', reason: 'job seekers first pick their line of work');
    await tester.tap(find.text(en.t('m.cat.skip')));
    await tester.pumpAndSettle();
    expect(loc(c), '/profile', reason: 'then add a CV link');
  });

  testWidgets('sign up to refer: company, role and an anonymous name on one page; the code comes next', (tester) async {
    final google = FakeGoogle(const SignInIdentity(idToken: 'tok-ref', email: 'omar@gmail.com', name: 'Omar Hassan'));
    final sent = <Map<dynamic, dynamic>>[];
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/google')) {
        sent.add(o.data as Map);
        if (sent.length == 1) return (404, {'code': 'GOOGLE_SIGNUP_REQUIRED', 'message': 'Finish'});
        return (201, tokens('a1', 'r1', role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER']));
      }
      if (o.path.endsWith('/companies')) return (200, []);
      if (o.path.endsWith('/referrer/nickname-suggestions')) return (200, ['Ginger Cat', 'Quiet Owl']);
      if (o.path.endsWith('/referrer/profile')) {
        return (
          200,
          {
            'userId': 1,
            'fullName': 'Omar',
            'verificationStatus': 'PENDING_VERIFICATION',
            'displayMode': 'ANONYMOUS',
            'payoutMode': 'DIRECT',
          },
        );
      }
      return (404, null);
    });
    final c = await pumpApp(tester, adapter: adapter, overrides: [googleAuthProvider.overrideWithValue(google)]);
    c.read(routerProvider).go('/register');
    await tester.pumpAndSettle();

    expect(find.text(en.t('signup.jobSearchIncluded')), findsOneWidget);
    await tester.tap(find.text(en.t('signup.refer')));
    await tester.pump();
    await tester.tap(find.text(en.t('m.auth.google')));
    await tester.pumpAndSettle();

    await tester.enterText(field(en.t('auth.linkedin')), 'https://www.linkedin.com/in/omar');
    // a company that isn't there yet is added (our team checks it)
    await tester.enterText(field(en.t('verify.company')), 'Valeo');
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('company.add', {'name': 'Valeo'})));
    await tester.pumpAndSettle();
    await tester.enterText(field(en.t('verify.role')), 'Senior Engineer');
    await tester.ensureVisible(find.text(en.t('verify.showRoleTitle')));
    await tester.tap(find.text(en.t('verify.showRoleTitle')));
    await tester.pump();
    await tester.ensureVisible(find.text(en.t('signup.stayAnonymous')));
    await tester.tap(find.text(en.t('signup.stayAnonymous')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Quiet Owl'));
    await tester.tap(find.text('Quiet Owl'), warnIfMissed: false);
    await tester.pump();
    await tester.tap(find.text(en.t('signup.create')));
    await tester.pumpAndSettle();

    expect(sent.last, {
      'idToken': 'tok-ref',
      'role': 'REFERRER',
      'fullName': 'Omar Hassan',
      'linkedinUrl': 'https://www.linkedin.com/in/omar',
      'companyName': 'Valeo',
      'roleTitle': 'Senior Engineer',
      'showRoleTitle': false,
      'anonymous': true,
      'nickname': 'Quiet Owl',
    });
    expect(loc(c), '/referrer/verification', reason: 'the company code is on the next page');
  });

  testWidgets('start referring from the profile: one tap, then the company code', (tester) async {
    var switched = false;
    final adapter = FakeAdapter(
      withRefresh((o) async {
        if (o.path.endsWith('/auth/switch-role')) {
          expect((o.data as Map)['role'], 'REFERRER');
          switched = true;
          return (200, tokens('a2', 'r2', role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER']));
        }
        if (o.path.endsWith('/referrer/profile')) {
          return (200, {'userId': 1, 'fullName': 'S', 'verificationStatus': 'UNVERIFIED', 'displayMode': 'PUBLIC', 'payoutMode': 'DIRECT'});
        }
        if (o.path.endsWith('/candidate/profile')) return (200, {'userId': 1, 'fullName': 'Sara', 'cvs': [], 'pointsBalance': 3});
        return (404, {'code': 'NOT_FOUND', 'message': ''});
      }),
    );
    final store = signedInStore();
    final c = await pumpApp(tester, adapter: adapter, store: store);
    c.read(routerProvider).go('/profile');
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.t('m.mode.card.referring')));
    await tester.pumpAndSettle();

    expect(switched, isTrue);
    expect((c.read(sessionProvider) as SignedIn).me.roles.length, 2);
    expect(store.refreshToken, 'r2');
    expect(c.read(routerProvider).routerDelegate.currentConfiguration.last.matchedLocation, '/referrer/verification');
  });
}

/// Google account picker stand-in: returns [id] (null = the person cancelled).
class FakeGoogle implements GoogleAuth {
  FakeGoogle(this.id);

  final SignInIdentity? id;
  int picks = 0;

  @override
  Ref get ref => throw UnimplementedError();

  @override
  Future<SignInIdentity?> pick(BuildContext context) async {
    picks++;
    return id;
  }

  @override
  Future<void> forget() async {}

  @override
  Future<bool> prepareWeb() async => false;

  @override
  Stream<void> get webPicks => const Stream.empty();
}
