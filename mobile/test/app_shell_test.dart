import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/app.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/features/common/mode_switch.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/app_mode.dart';
import 'package:insider_referral/core/auth/session.dart';
import 'package:insider_referral/core/i18n/i18n.dart';
import 'package:insider_referral/core/preferences.dart';
import 'package:insider_referral/features/opportunities/opportunity_detail_screen.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_harness.dart' show DisposeWithTree, pumpApp, signedInStore;
import 'support/fakes.dart';

class _FixedSession extends SessionController {
  _FixedSession(this._initial);

  final SessionState _initial;

  @override
  SessionState build() => _initial;

  /// The server answers with the same account acting as [role].
  final switchedTo = <Role>[];

  @override
  Future<void> switchRole(Role role) async {
    switchedTo.add(role);
    final s = state as SignedIn;
    state = SignedIn(Me.fromJson({...s.me.toJson(), 'role': role.wire}), referrerStatus: s.referrerStatus);
  }
}

Map<String, String> _read(String f) =>
    (jsonDecode(File('assets/i18n/$f').readAsStringSync()) as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));

final _dicts = Dictionaries(ar: _read('ar.json'), en: _read('en.json'));

Future<ProviderContainer> _pump(WidgetTester tester, SessionState session, {String? goTo, Map<String, Object> saved = const {}}) async {
  SharedPreferences.setMockInitialValues({'onboardingSeen': true, 'lang': 'en', ...saved});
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
  await tester.pumpWidget(
    DisposeWithTree(
      container: c,
      child: UncontrolledProviderScope(container: c, child: const App()),
    ),
  );
  await tester.pumpAndSettle();
  if (goTo != null) {
    c.read(routerProvider).go(goTo);
    await tester.pumpAndSettle();
  }
  return c;
}

SignedIn _user(String role, {VerificationStatus? status}) => SignedIn(Me.fromJson(meJson(role: role)), referrerStatus: status);

/// A referrer account: job search is included.
SignedIn _both({VerificationStatus? status}) => SignedIn(
  Me.fromJson(meJson(role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER'])),
  referrerStatus: status,
);

/// A tab in the bottom bar.
Finder _tab(String key) => find.descendant(of: find.byType(NavigationBar), matching: find.text(_dicts.en[key]!));

TextDirection _dir(WidgetTester tester) => Directionality.of(tester.element(find.byType(NavigationBar)));

void main() {
  testWidgets('starts in English; Settings switches to Arabic (right-to-left) at once and remembers it', (tester) async {
    await initializeDateFormatting();
    final c = await pumpApp(tester, adapter: FakeAdapter(withRefresh((o) async => (200, []))), store: signedInStore(), lang: null);
    TextDirection dir() => Directionality.of(tester.element(find.byType(Scaffold).first));
    expect(find.text('Jobs'), findsWidgets);
    expect(dir(), TextDirection.ltr);

    c.read(routerProvider).go('/settings');
    await tester.pumpAndSettle();
    expect(find.text(_dicts.en['m.settings.language']!), findsOneWidget);
    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();
    expect(find.text('اللغة'), findsOneWidget);
    expect(dir(), TextDirection.rtl);
    expect(c.read(sharedPrefsProvider).getString('lang'), 'ar');

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text(_dicts.en['m.settings.language']!), findsOneWidget);
    expect(dir(), TextDirection.ltr);
  });

  testWidgets('job seeker: Jobs, Requests, Alerts, Profile; English left-to-right like the website', (tester) async {
    await _pump(tester, _user('CANDIDATE'));
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(_tab('m.nav.jobs'), findsOneWidget);
    expect(_tab('m.nav.myPosts'), findsNothing);
    expect(_dir(tester), TextDirection.ltr);
  });

  testWidgets('someone who refers starts in referring mode: requests to review and My posts, no Jobs tab', (tester) async {
    await _pump(tester, _both(status: VerificationStatus.verified));
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text(_dicts.en['m.nav.myPosts']!), findsOneWidget);
    expect(find.text(_dicts.en['m.nav.jobs']!), findsNothing);
    expect(find.text(_dicts.en['m.nav.requests']!), findsNWidgets(2), reason: 'the open tab and its page');
  });

  testWidgets('the mode switch lives in the profile: one tap to job hunting reshapes the tabs, nothing asked, remembered', (tester) async {
    final c = await _pump(tester, _both(status: VerificationStatus.verified));
    expect(find.text(_dicts.en['m.mode.card.seeking']!), findsNothing, reason: 'not in the top bars any more');
    c.read(routerProvider).go('/profile');
    await tester.pumpAndSettle();
    expect(find.byType(ModeCard), findsOneWidget);
    await tester.ensureVisible(find.text(_dicts.en['m.mode.card.seeking']!));
    await tester.tap(find.text(_dicts.en['m.mode.card.seeking']!));
    await tester.pumpAndSettle();
    expect(c.read(appModeProvider), AppMode.seeking);
    expect(find.text(_dicts.en['m.nav.jobs']!), findsOneWidget);
    expect(find.text(_dicts.en['m.nav.myPosts']!), findsNothing);
    expect(find.text(_dicts.en['m.mode.now.seeking']!), findsOneWidget);
    expect(c.read(sharedPrefsProvider).getString(AppModeController.key), 'seeking');
    expect(c.read(meProvider)!.role, Role.candidate, reason: 'the server remembers the side too (after a reinstall)');
    String location() => c.read(routerProvider).routerDelegate.currentConfiguration.last.matchedLocation;
    expect(location(), '/profile', reason: 'switching keeps you on the profile');

    await tester.ensureVisible(find.text(_dicts.en['m.mode.card.referring']!));
    await tester.tap(find.text(_dicts.en['m.mode.card.referring']!));
    await tester.pumpAndSettle();
    expect(c.read(appModeProvider), AppMode.referring);
    expect(find.text(_dicts.en['m.nav.myPosts']!), findsOneWidget);
    expect(location(), '/profile');
  });

  // the account's current side decides (the server keeps it per account); a mode saved on the phone by someone
  // else (or before) doesn't: a new referrer never opens in the last person's job-hunting mode
  for (final (signedInAs, mode, tab, notTab) in [
    ('CANDIDATE', 'seeking', 'm.nav.jobs', 'm.nav.myPosts'),
    ('REFERRER', 'referring', 'm.nav.myPosts', 'm.nav.jobs'),
  ]) {
    for (final saved in ['seeking', 'referring']) {
      testWidgets('signed in as $signedInAs opens in $mode, whatever the phone saved ($saved)', (tester) async {
        final account = SignedIn(
          Me.fromJson(meJson(role: signedInAs, roles: ['CANDIDATE', 'REFERRER'])),
          referrerStatus: VerificationStatus.verified,
        );
        final c = await _pump(tester, account, saved: {AppModeController.key: saved});
        expect(c.read(appModeProvider).name, mode);
        expect(_tab(tab), findsOneWidget);
        expect(_tab(notTab), findsNothing);
      });
    }
  }

  testWidgets('company not confirmed yet: starts on the jobs; the referrer tabs explain what to do', (tester) async {
    await _pump(tester, _both(status: VerificationStatus.unverified), goTo: '/referrer/offers');
    expect(find.text(_dicts.en['m.gate.verify']!), findsOneWidget);
    expect(find.text(_dicts.en['m.gate.verifyNow']!), findsOneWidget);
  });

  testWidgets('push deep link /opportunities/7 opens the full-screen page, not the tab', (tester) async {
    await _pump(tester, _user('REFERRER', status: VerificationStatus.verified), goTo: '/opportunities/7');
    expect(tester.widget<OpportunityDetailScreen>(find.byType(OpportunityDetailScreen)).id, 7);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('/requests/42/chat opens the chat page', (tester) async {
    await _pump(tester, _user('CANDIDATE'), goTo: '/requests/42/chat');
    expect(find.text(_dicts.en['chat.title']!), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('signed out goes to login; dark by default, the theme button flips light and dark', (tester) async {
    final c = await _pump(tester, const SignedOut());
    expect(find.text(_dicts.en['auth.loginTitle']!), findsOneWidget);
    expect(c.read(themeModeProvider), ThemeMode.dark);
    await tester.tap(find.byTooltip(_dicts.en['theme.dark']!));
    await tester.pumpAndSettle();
    expect(c.read(themeModeProvider), ThemeMode.light);
    expect(c.read(sharedPrefsProvider).getString('themeMode'), 'light');
    await tester.tap(find.byTooltip(_dicts.en['theme.light']!));
    await tester.pumpAndSettle();
    expect(c.read(themeModeProvider), ThemeMode.dark);
    expect(c.read(sharedPrefsProvider).getString('themeMode'), 'dark');
  });
}
