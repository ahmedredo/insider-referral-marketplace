import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/app.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/auth/session.dart';
import 'package:insider_referral/core/i18n/i18n.dart';
import 'package:insider_referral/core/preferences.dart';
import 'package:insider_referral/features/opportunities/opportunity_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

class _FixedSession extends SessionController {
  _FixedSession(this._initial);

  final SessionState _initial;

  @override
  SessionState build() => _initial;
}

Map<String, String> _read(String f) =>
    (jsonDecode(File('assets/i18n/$f').readAsStringSync()) as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));

final _dicts = Dictionaries(ar: _read('ar.json'), en: _read('en.json'));

Future<ProviderContainer> _pump(WidgetTester tester, SessionState session, {Lang lang = Lang.ar, String? goTo}) async {
  SharedPreferences.setMockInitialValues({'lang': lang.name, 'onboardingSeen': true});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      dictionariesProvider.overrideWithValue(_dicts),
      useGoogleFontsProvider.overrideWithValue(false),
      sessionProvider.overrideWith(() => _FixedSession(session)),
      // screens load data; answer everything with an empty 404 instead of touching the network
      httpAdapterProvider.overrideWithValue(FakeAdapter((o) async => (404, {'code': 'NOT_FOUND', 'message': ''}))),
    ],
  );
  addTearDown(c.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const App()));
  await tester.pumpAndSettle();
  if (goTo != null) {
    c.read(routerProvider).go(goTo);
    await tester.pumpAndSettle();
  }
  return c;
}

SignedIn _user(String role, {VerificationStatus? status}) => SignedIn(Me.fromJson(meJson(role: role)), referrerStatus: status);

TextDirection _dir(WidgetTester tester) => Directionality.of(tester.element(find.byType(NavigationBar)));

void main() {
  testWidgets('candidate lands on Opportunities, Arabic is right-to-left', (tester) async {
    await _pump(tester, _user('CANDIDATE'));
    expect(find.text(_dicts.ar['nav.opportunities']!), findsWidgets);
    expect(find.text(_dicts.ar['nav.myRequests']!), findsOneWidget);
    expect(_dir(tester), TextDirection.rtl);
  });

  testWidgets('English is left-to-right', (tester) async {
    await _pump(tester, _user('CANDIDATE'), lang: Lang.en);
    expect(find.text('My requests'), findsOneWidget);
    expect(_dir(tester), TextDirection.ltr);
  });

  testWidgets('verified referrer gets the referrer tabs', (tester) async {
    await _pump(tester, _user('REFERRER', status: VerificationStatus.verified), lang: Lang.en);
    expect(find.text(_dicts.en['nav.incoming']!), findsOneWidget);
    expect(find.text('My offers'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
  });

  testWidgets('unverified referrer lands on verification', (tester) async {
    await _pump(tester, _user('REFERRER', status: VerificationStatus.unverified), lang: Lang.en);
    expect(find.text(_dicts.en['verify.title']!), findsOneWidget);
  });

  testWidgets('push deep link /opportunities/7 opens the full-screen page, not the tab', (tester) async {
    await _pump(
      tester,
      _user('REFERRER', status: VerificationStatus.verified),
      lang: Lang.en,
      goTo: '/opportunities/7',
    );
    expect(tester.widget<OpportunityDetailScreen>(find.byType(OpportunityDetailScreen)).id, 7);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('/requests/42/chat opens the chat page', (tester) async {
    await _pump(tester, _user('CANDIDATE'), lang: Lang.en, goTo: '/requests/42/chat');
    expect(find.text(_dicts.en['chat.title']!), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('signed out goes to login; language switch in settings flips the app instantly', (tester) async {
    final c = await _pump(tester, const SignedOut());
    expect(find.text(_dicts.ar['auth.loginTitle']!), findsOneWidget);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(c.read(langProvider), Lang.en);
    expect(find.text('Settings'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Settings'))), TextDirection.ltr);
    expect(c.read(sharedPrefsProvider).getString('lang'), 'en');
  });
}
