import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/auth/session.dart';
import 'package:insider_referral/core/auth/token_store.dart';
import 'package:insider_referral/core/i18n/i18n.dart';
import 'package:insider_referral/core/preferences.dart';

import 'support/app_harness.dart';
import 'support/fakes.dart';

String loc(dynamic c) => c.read(routerProvider).routerDelegate.currentConfiguration.uri.path as String;

void main() {
  testWidgets('onboarding: three slides, ends on sign up, never shown again', (tester) async {
    final c = await pumpApp(tester, adapter: FakeAdapter((o) async => (404, null)), onboardingSeen: false, lang: Lang.ar);
    expect(find.text(ar.t('app.slogan')), findsOneWidget);

    await tester.tap(find.text(ar.t('common.next')));
    await tester.pumpAndSettle();
    expect(find.text(ar.t('m.onb.s2.title')), findsOneWidget);
    await tester.tap(find.text(ar.t('common.next')));
    await tester.pumpAndSettle();
    expect(find.text(ar.t('m.onb.s3.title')), findsOneWidget);

    await tester.tap(find.text(ar.t('nav.register')));
    await tester.pumpAndSettle();
    expect(loc(c), '/register');
    expect(c.read(sharedPrefsProvider).getBool('onboardingSeen'), isTrue);
  });

  testWidgets('login with username: checks fields, translated server error, then the role home', (tester) async {
    const password = 'secret123';
    Map<dynamic, dynamic>? sent;
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/login')) {
        expect(o.headers['X-Client'], 'mobile');
        sent = o.data as Map;
        if (sent!['password'] != password) return (401, {'code': 'BAD_CREDENTIALS', 'message': 'Bad credentials'});
        return (200, tokens('a1', 'r1'));
      }
      return (404, null);
    });
    final store = MemoryTokenStore();
    final c = await pumpApp(tester, adapter: adapter, store: store);
    expect(loc(c), '/login');
    expect(find.text(en.t('auth.username')), findsOneWidget);

    await tester.tap(find.text(en.t('nav.login')).last);
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.val.required')), findsNWidgets(2));
    expect(adapter.count('/auth/login'), 0);

    await tester.enterText(field(en.t('auth.username')), ' Sara.Test ');
    await tester.enterText(field(en.t('auth.password')), 'wrong');
    await tester.tap(find.text(en.t('nav.login')).last);
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.BAD_CREDENTIALS')), findsOneWidget);
    expect(en.t('err.BAD_CREDENTIALS'), contains('username'));
    expect(sent, {'username': 'Sara.Test', 'password': 'wrong'}, reason: 'trimmed; the server ignores case');

    await tester.enterText(field(en.t('auth.password')), 'secret123');
    await tester.tap(find.text(en.t('nav.login')).last);
    await tester.pumpAndSettle();
    expect(loc(c), '/opportunities');
    expect(store.refreshToken, 'r1');
  });

  testWidgets('register: role first, username (no email, no phone), taken username under its field', (tester) async {
    Map<dynamic, dynamic>? sent;
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/register')) {
        sent = o.data as Map;
        if (sent!['username'] == 'taken.name') return (409, {'code': 'USERNAME_TAKEN', 'message': 'taken'});
        return (201, tokens('a1', 'r1', role: 'REFERRER'));
      }
      if (o.path.endsWith('/referrer/profile')) {
        return (
          200,
          {'userId': 1, 'fullName': 'Mona', 'verificationStatus': 'UNVERIFIED', 'displayMode': 'ANONYMOUS', 'payoutMode': 'DIRECT'},
        );
      }
      return (404, null);
    });
    final c = await pumpApp(tester, adapter: adapter);
    c.read(routerProvider).go('/register');
    await tester.pumpAndSettle();
    expect(find.text(en.t('auth.bothRolesHint')), findsOneWidget);

    final cont = find.widgetWithText(FilledButton, en.t('m.auth.continue'));
    expect(tester.widget<FilledButton>(cont).onPressed, isNull, reason: 'pick a role first');
    await tester.tap(find.text(en.t('auth.roleReferrer')));
    await tester.pump();
    await tester.tap(cont);
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNWidgets(4), reason: 'name, username, password, LinkedIn');
    await tester.enterText(field(en.t('auth.fullName')), 'Mona Ali');
    await tester.enterText(field(en.t('auth.username')), 'mona ali');
    await tester.enterText(field(en.t('auth.password')), 'secret123');
    await tester.enterText(field(en.t('auth.linkedin')), 'https://www.linkedin.com/in/mona');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.register')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.INVALID_USERNAME')), findsOneWidget, reason: 'checked before sending');
    expect(sent, isNull);

    await tester.enterText(field(en.t('auth.username')), 'Taken.Name');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.register')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.USERNAME_TAKEN')), findsOneWidget);
    expect(sent!.keys, containsAll(['username', 'password', 'role', 'fullName', 'linkedinUrl', 'locale']));
    expect(sent!.containsKey('email') || sent!.containsKey('phone'), isFalse);
    expect(sent!['username'], 'taken.name', reason: 'sent lowercase');

    await tester.enterText(field(en.t('auth.username')), 'mona.ali');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.register')));
    await tester.pumpAndSettle();
    // no phone step: a new referrer goes straight to LinkedIn verification
    expect(loc(c), '/referrer/verification');
  });

  testWidgets('add the referrer role from settings: explained first, then switched', (tester) async {
    var switched = false;
    final adapter = FakeAdapter(
      withRefresh((o) async {
        if (o.path.endsWith('/auth/switch-role')) {
          expect((o.data as Map)['role'], 'REFERRER');
          switched = true;
          return (200, tokens('a2', 'r2', role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER']));
        }
        if (o.path.endsWith('/referrer/profile')) {
          return (
            200,
            {'userId': 1, 'fullName': 'S', 'verificationStatus': 'VERIFIED', 'displayMode': 'ANONYMOUS', 'payoutMode': 'DIRECT'},
          );
        }
        if (o.path.endsWith('/requests')) return (200, <Object?>[]);
        return (404, {'code': 'NOT_FOUND', 'message': ''});
      }),
    );
    final store = signedInStore();
    final c = await pumpApp(tester, adapter: adapter, store: store);
    c.read(routerProvider).push('/settings');
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.t('mode.becomeReferrer')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('mode.addText.REFERRER')), findsOneWidget);
    expect(switched, isFalse, reason: 'nothing happens before confirming');
    await tester.tap(find.widgetWithText(FilledButton, en.t('mode.add')));
    await tester.pumpAndSettle();

    expect(switched, isTrue);
    final me = (c.read(sessionProvider) as SignedIn).me;
    expect(me.role.name, 'referrer');
    expect(me.roles.length, 2);
    expect(store.refreshToken, 'r2', reason: 'switching rotates the refresh token');
    expect(loc(c), '/referrer/requests');
  });
}
