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

  testWidgets('login: email and password; no Google button while Google sign-in is off', (tester) async {
    Map<dynamic, dynamic>? sent;
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/login')) {
        sent = o.data as Map;
        if ((o.data as Map)['password'] != 'secret123') return (401, {'code': 'BAD_CREDENTIALS', 'message': 'Wrong'});
        return (200, tokens('a1', 'r1'));
      }
      if (o.path.endsWith('/opportunities')) return (200, {'content': [], 'totalElements': 0, 'totalPages': 0, 'number': 0, 'size': 20});
      return (404, null);
    });
    final store = MemoryTokenStore();
    final c = await pumpApp(tester, adapter: adapter, store: store);
    expect(loc(c), '/login');
    expect(find.text(en.t('m.auth.google')), findsNothing, reason: 'the server has no Google client id');
    expect(find.text(en.t('pw.forgotLink')), findsOneWidget);

    await tester.enterText(field(en.t('auth.email')), 'not-an-email');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.login')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.val.email')), findsOneWidget);
    expect(sent, isNull, reason: 'checked before sending');

    await tester.enterText(field(en.t('auth.email')), 'sara@test.dev');
    await tester.enterText(field(en.t('auth.password')), 'wrong-one');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.login')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.BAD_CREDENTIALS')), findsOneWidget);

    await tester.enterText(field(en.t('auth.password')), 'secret123');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.login')));
    await tester.pumpAndSettle();
    expect(sent, {'email': 'sara@test.dev', 'password': 'secret123'});
    expect(loc(c), '/opportunities');
    expect(store.refreshToken, 'r1');
  });

  testWidgets('login: Continue with Google signs a known account in', (tester) async {
    final google = FakeGoogle(const GoogleIdentity(idToken: 'tok-sara', email: 'sara@gmail.com', name: 'Sara Ali'));
    Map<dynamic, dynamic>? sent;
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/google/config')) return (200, {'clientId': 'web-client-id'});
      if (o.path.endsWith('/auth/google')) {
        sent = o.data as Map;
        return (200, tokens('a1', 'r1'));
      }
      if (o.path.endsWith('/opportunities')) return (200, {'content': [], 'totalElements': 0, 'totalPages': 0, 'number': 0, 'size': 20});
      return (404, null);
    });
    final c = await pumpApp(tester, adapter: adapter, overrides: [googleAuthProvider.overrideWithValue(google)]);
    await tester.tap(find.text(en.t('m.auth.google')));
    await tester.pumpAndSettle();
    expect(sent, {'idToken': 'tok-sara'});
    expect(loc(c), '/opportunities');
  });

  testWidgets('a new Google account finishes sign-up with a name and role, then the account steps', (tester) async {
    final google = FakeGoogle(const GoogleIdentity(idToken: 'tok-new', email: 'new@gmail.com', name: 'New Person'));
    final sent = <Map<dynamic, dynamic>>[];
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/google/config')) return (200, {'clientId': 'web-client-id'});
      if (o.path.endsWith('/auth/google')) {
        sent.add(o.data as Map);
        if (sent.length == 1) return (404, {'code': 'GOOGLE_SIGNUP_REQUIRED', 'message': 'Finish'});
        return (201, tokens('a1', 'r1', role: 'REFERRER'));
      }
      return (404, null);
    });
    final c = await pumpApp(tester, adapter: adapter, overrides: [googleAuthProvider.overrideWithValue(google)]);
    await tester.tap(find.text(en.t('m.auth.google')));
    await tester.pumpAndSettle();
    expect(loc(c), '/register');
    expect(find.text(en.t('auth.googleFinish', {'email': 'new@gmail.com'})), findsOneWidget);
    expect(find.text(en.t('auth.password')), findsNothing, reason: 'Google accounts need no password');
    expect(tester.widget<TextField>(field(en.t('auth.fullName'))).controller!.text, 'New Person', reason: 'from Google');

    await tester.tap(find.text(en.t('auth.roleReferrer')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.register')));
    await tester.pumpAndSettle();

    expect(sent.last, {'idToken': 'tok-new', 'role': 'REFERRER', 'fullName': 'New Person'});
    expect(loc(c), '/account', reason: 'email and LinkedIn steps come next');
  });

  testWidgets('sign up with email: both roles, the server error goes under the email field', (tester) async {
    final sent = <Map<dynamic, dynamic>>[];
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/register')) {
        sent.add(o.data as Map);
        if (sent.length == 1) return (409, {'code': 'EMAIL_TAKEN', 'message': 'taken'});
        return (201, tokens('a1', 'r1', roles: ['CANDIDATE', 'REFERRER']));
      }
      return (404, null);
    });
    final c = await pumpApp(tester, adapter: adapter);
    c.read(routerProvider).go('/register');
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.t('auth.roleBoth')));
    await tester.pump();
    await tester.enterText(field(en.t('auth.fullName')), 'Mona Ali');
    await tester.enterText(field(en.t('auth.email')), 'mona@test.dev');
    await tester.enterText(field(en.t('auth.password')), 'short');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.register')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.val.password')), findsOneWidget);
    expect(sent, isEmpty);

    await tester.enterText(field(en.t('auth.password')), 'secret123');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.register')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.EMAIL_TAKEN')), findsOneWidget);

    await tester.enterText(field(en.t('auth.email')), 'mona.ali@test.dev');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.register')));
    await tester.pumpAndSettle();
    expect(sent.last, {
      'email': 'mona.ali@test.dev',
      'password': 'secret123',
      'role': 'CANDIDATE',
      'fullName': 'Mona Ali',
      'bothRoles': true,
    });
    expect(loc(c), '/account');
  });

  testWidgets('start referring from the profile: explained first, then the company code (no switching around)', (tester) async {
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

    await tester.tap(find.text(en.t('m.referring.start')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('mode.addText.REFERRER')), findsOneWidget);
    expect(switched, isFalse, reason: 'nothing happens before confirming');
    await tester.tap(find.widgetWithText(FilledButton, en.t('mode.add')));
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

  final GoogleIdentity? id;
  int picks = 0;

  @override
  Ref get ref => throw UnimplementedError();

  @override
  Future<GoogleIdentity?> pick(BuildContext context) async {
    picks++;
    return id;
  }

  @override
  Future<void> forget() async {}
}
