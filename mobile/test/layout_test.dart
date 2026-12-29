// Every screen in both languages on small phones, with large phone font sizes and with the keyboard open: no layout may overflow
// (no yellow-black "OVERFLOWED" stripes) and no text field may be squeezed out of sight.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/preferences.dart';
import 'package:insider_referral/core/api/models.dart' hide Page;
import 'package:insider_referral/core/auth/token_store.dart';
import 'package:insider_referral/core/i18n/i18n.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'candidate_flows_test.dart' as cand;
import 'referrer_flows_test.dart' as refr;
import 'support/app_harness.dart';
import 'support/fakes.dart';

/// A phone: logical screen size, the phone's font size setting, and the keyboard height (0 = closed).
typedef Phone = ({String name, Size size, double textScale, double keyboard});

const phones = <Phone>[
  (name: 'small phone', size: Size(320, 640), textScale: 1.0, keyboard: 0),
  (name: 'large font', size: Size(360, 760), textScale: 1.3, keyboard: 0),
  (name: 'largest font', size: Size(360, 760), textScale: 2.0, keyboard: 0),
  (name: 'keyboard open', size: Size(360, 760), textScale: 1.3, keyboard: 340),
  (name: 'small phone, keyboard open', size: Size(320, 640), textScale: 1.3, keyboard: 300),
];

/// "page>key" also taps the text (or button) with that name on the page: what opens behind a tap must fit too.
const guestPages = ['/onboarding', '/login', '/login?admin=1', '/register', '/register?role=REFERRER', '/forgot-password'];

const candidatePages = [
  '/opportunities',
  '/opportunities/7',
  '/requests',
  '/notifications',
  '/profile',
  '/account',
  '/account/password',
  '/settings',
  '/chats',
  '/requests/1',
  '/requests/1/chat',
  '/categories',
  '/opportunities>m.filters.title',
  '/opportunities/7>signup.continue',
  '/opportunities/7>m.job.details',
  '/profile>m.profile.edit',
  '/profile>m.profile.myCv',
  '/profile>candidate.interests',
  '/profile>m.profile.help',
];

/// A job seeker's own requests at different steps.
const seekerRequestPages = ['/requests/2', '/requests/2>m.j.see', '/requests/4', '/requests/4>m.j.see', '/requests/4>m.j.more'];

const referrerPages = [
  '/profile>m.profile.edit',
  '/requests',
  '/referrer/offers',
  '/referrer/post',
  '/referrer/profile',
  '/referrer/verification',
  '/referrer/commissions',
  '/profile',
  '/requests/2',
  '/settings',
  '/settings/privacy',
  '/requests/4>m.j.see',
  '/referrer/offers>m.posts.more',
  '/referrer/post>m.post.more',
];

void main() {
  setUpAll(initializeDateFormatting);
  for (final (lang, phone) in [for (final l in Lang.values) for (final p in phones) (l, p)]) {
    group('${lang.name}, ${phone.name}', () {
      testWidgets('signed out', (tester) async {
        await _check(tester, lang, phone, FakeAdapter(withRefresh((o) async => (404, {'code': 'NOT_FOUND', 'message': ''}))), null, guestPages);
      });
      testWidgets('job seeker', (tester) async {
        await _check(tester, lang, phone, cand.Backend().adapter, signedInStore(), candidatePages);
      });
      testWidgets('job seeker: their requests', (tester) async {
        final b = refr.Backend()..side = 'CANDIDATE';
        await _check(tester, lang, phone, FakeAdapter(withRefresh(b.adapter.handler)), signedInStore(), seekerRequestPages);
      });
      testWidgets('referrer', (tester) async {
        await _check(
          tester,
          lang,
          phone,
          refr.Backend().adapter,
          signedInStore(role: 'REFERRER', roles: ['CANDIDATE', 'REFERRER'])..referrerStatus = VerificationStatus.verified,
          referrerPages,
        );
      });
    });
  }
}

Future<void> _check(WidgetTester tester, Lang lang, Phone phone, FakeAdapter adapter, MemoryTokenStore? store, List<String> pages) async {
  tester.platformDispatcher.textScaleFactorTestValue = phone.textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final c = await pumpApp(tester, adapter: adapter, store: store, lang: lang, size: phone.size);
  if (phone.keyboard > 0) {
    tester.view.viewInsets = FakeViewPadding(bottom: phone.keyboard);
    addTearDown(tester.view.resetViewInsets);
  }
  final problems = <String>[];
  final original = FlutterError.onError;
  for (final page in pages) {
    FlutterError.onError = (d) {
      final msg = d.exceptionAsString().split('\n').first;
      problems.add('$page: $msg');
      if (const bool.fromEnvironment('LAYOUT_DEBUG')) debugPrint(d.toString());
    };
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    final [route, ...open] = page.split('>');
    c.read(routerProvider).go(route);
    await settle();
    for (final key in open) {
      final name = c.read(i18nProvider).t(key);
      final target = find.byWidgetPredicate((w) => w is Text && w.data == name || w is Tooltip && w.message == name || w is Semantics && w.properties.hint == name);
      for (var i = 0; i < 40 && target.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -120), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (target.evaluate().isEmpty) {
        problems.add('$page: "$name" is not on the page');
        continue;
      }
      await tester.ensureVisible(target.last);
      await tester.pump();
      await tester.tap(target.last, warnIfMissed: false);
      await settle();
    }
    // with the keyboard up, every visible text field must keep room to show its text
    if (phone.keyboard > 0) {
      for (final e in find.byType(EditableText).hitTestable().evaluate()) {
        final box = e.renderObject! as RenderBox;
        if (box.hasSize && box.size.height < 16) problems.add('$page: a text field is squeezed to ${box.size.height}px');
      }
    }
    if (open.isNotEmpty) {
      Navigator.of(tester.element(find.byType(Scaffold).first), rootNavigator: true).popUntil((r) => r.settings is Page);
      await settle();
    }
    FlutterError.onError = original;
  }
  FlutterError.onError = original;
  expect(problems.toSet().toList(), isEmpty, reason: '${phone.name}: layout problems');
}
