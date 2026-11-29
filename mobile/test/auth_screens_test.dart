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

  testWidgets('login: checks fields, shows the translated server error, then lands on the role home', (tester) async {
    const password = 'secret123';
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/login')) {
        expect(o.headers['X-Client'], 'mobile');
        final body = o.data as Map;
        if (body['password'] != password) return (401, {'code': 'BAD_CREDENTIALS', 'message': 'Bad credentials'});
        return (200, tokens('a1', 'r1'));
      }
      return (404, null);
    });
    final store = MemoryTokenStore();
    final c = await pumpApp(tester, adapter: adapter, store: store);
    expect(loc(c), '/login');

    await tester.tap(find.text(en.t('nav.login')).last);
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.val.required')), findsNWidgets(2));
    expect(adapter.count('/auth/login'), 0);

    await tester.enterText(field(en.t('auth.email')), 'mona@');
    await tester.tap(find.text(en.t('nav.login')).last);
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.val.email')), findsOneWidget);
    expect(adapter.count('/auth/login'), 0);

    await tester.enterText(field(en.t('auth.email')), 'mona@test.dev');
    await tester.enterText(field(en.t('auth.password')), 'wrong');
    await tester.tap(find.text(en.t('nav.login')).last);
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.BAD_CREDENTIALS')), findsOneWidget);

    await tester.enterText(field(en.t('auth.password')), 'secret123');
    await tester.tap(find.text(en.t('nav.login')).last);
    await tester.pumpAndSettle();
    expect(loc(c), '/opportunities');
    expect(store.refreshToken, 'r1');
  });

  testWidgets('register: role first, server field errors under the input, then the OTP screen', (tester) async {
    Map<dynamic, dynamic>? sent;
    var otpSends = 0;
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/register')) {
        sent = o.data as Map;
        if (sent!['email'] == 'taken@test.dev') return (409, {'code': 'EMAIL_TAKEN', 'message': 'taken'});
        return (201, {...tokens('a1', 'r1', role: 'REFERRER'), 'user': meJson(role: 'REFERRER', phoneVerified: false)});
      }
      if (o.path.endsWith('/referrer/profile')) return (403, {'code': 'PHONE_NOT_VERIFIED', 'message': ''});
      if (o.path.endsWith('/auth/phone/otp')) {
        otpSends++;
        return (202, null);
      }
      return (404, null);
    });
    final c = await pumpApp(tester, adapter: adapter);
    c.read(routerProvider).go('/register');
    await tester.pumpAndSettle();

    final cont = find.widgetWithText(FilledButton, en.t('m.auth.continue'));
    expect(tester.widget<FilledButton>(cont).onPressed, isNull, reason: 'pick a role first');
    await tester.tap(find.text(en.t('auth.roleReferrer')));
    await tester.pump();
    await tester.tap(cont);
    await tester.pumpAndSettle();

    await tester.enterText(field(en.t('auth.fullName')), 'Mona Ali');
    await tester.enterText(field(en.t('auth.email')), 'taken@test.dev');
    await tester.enterText(field(en.t('auth.password')), 'secret123');
    await tester.enterText(field(en.t('auth.phone')), '٠١٠١٢٣٤٥٦٧٨');
    await tester.enterText(field(en.t('auth.linkedin')), 'https://www.linkedin.com/in/mona');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.register')));
    await tester.pumpAndSettle();

    expect(find.text(en.t('err.EMAIL_TAKEN')), findsOneWidget);
    expect(sent!['phone'], '01012345678', reason: 'Arabic digits are sent as ASCII');
    expect(sent!['role'], 'REFERRER');
    expect(sent!['locale'], 'en');

    await tester.enterText(field(en.t('auth.email')), 'mona@test.dev');
    await tester.tap(find.widgetWithText(FilledButton, en.t('nav.register')));
    await tester.pumpAndSettle();

    expect(loc(c), '/verify-phone');
    expect(otpSends, 1, reason: 'the code is sent automatically once');
  });

  testWidgets('OTP: wrong code shows an error, right code verifies and candidates go to their profile', (tester) async {
    var verified = false;
    final adapter = FakeAdapter(
      withRefresh(phoneVerified: false, (o) async {
        if (o.path.endsWith('/auth/phone/otp')) return (202, null);
        if (o.path.endsWith('/auth/phone/verify')) {
          if ((o.data as Map)['code'] != '123456') return (400, {'code': 'OTP_INVALID', 'message': 'Wrong code'});
          verified = true;
          return (200, meJson());
        }
        return (404, null);
      }),
    );
    final c = await pumpApp(tester, adapter: adapter, store: signedInStore(phoneVerified: false));
    expect(loc(c), '/verify-phone');
    expect(adapter.count('/auth/phone/otp'), 1);
    expect(find.textContaining('You can ask for a new code in'), findsOneWidget, reason: 'resend waits 60s');
    expect(find.text(en.t('auth.resendCode')), findsNothing);

    await tester.enterText(find.byType(TextField), '٦٥٤٣٢١');
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.OTP_INVALID')), findsOneWidget);
    expect(verified, isFalse);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    expect(verified, isTrue);
    expect((c.read(sessionProvider) as SignedIn).me.phoneVerified, isTrue);
    expect(loc(c), '/candidate/profile');
  });

  testWidgets('OTP: reopening within 10 minutes does not send another code (3 per 10 min limit)', (tester) async {
    final adapter = FakeAdapter(withRefresh(phoneVerified: false, (o) async => (202, null)));
    await pumpApp(
      tester,
      adapter: adapter,
      store: signedInStore(phoneVerified: false),
      prefs: {'otpSentAt:1': DateTime.now().subtract(const Duration(minutes: 2)).millisecondsSinceEpoch},
    );
    expect(adapter.count('/auth/phone/otp'), 0);
    expect(find.text(en.t('auth.resendCode')), findsOneWidget);
  });
}
