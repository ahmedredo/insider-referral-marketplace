import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/auth/session.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'support/app_harness.dart';
import 'support/fakes.dart';

/// Records the links the app opens instead of leaving the test.
class FakeLauncher extends UrlLauncherPlatform with MockPlatformInterfaceMixin {
  final opened = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

Map<String, Object?> verification(String status, {bool expired = false}) => {
  'id': 5,
  'status': status,
  if (status == 'PENDING') 'otp': '482913',
  'platformLinkedinUrl': 'https://www.linkedin.com/company/insider-referral',
  'linkedinUrl': 'https://www.linkedin.com/in/mona',
  'companyName': 'Acme',
  'roleTitle': 'Backend Engineer',
  'expiresAt': DateTime.now().toUtc().add(const Duration(hours: 23)).toIso8601String(),
  'expired': expired,
  'createdAt': DateTime.now().toUtc().toIso8601String(),
};

Map<String, Object?> profile(String status) => {
  'userId': 1,
  'fullName': 'Mona',
  'verificationStatus': status,
  'displayMode': 'ANONYMOUS',
  'payoutMode': 'DIRECT',
};

void main() {
  // the countdown ticks every second, so these tests pump fixed durations instead of settling
  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('no code yet -> form; generating shows a big copyable code', (tester) async {
    Map<String, Object?>? current;
    Map<dynamic, dynamic>? started;
    final adapter = FakeAdapter(
      withRefresh(role: 'REFERRER', (o) async {
        if (o.path.endsWith('/referrer/profile')) return (200, profile('UNVERIFIED'));
        if (o.path.endsWith('/companies')) {
          return (
            200,
            [
              {'id': 1, 'name': 'Acme'},
            ],
          );
        }
        if (o.path.endsWith('/referrer/verification') && o.method == 'GET') {
          return current == null ? (404, {'code': 'NOT_FOUND', 'message': ''}) : (200, current);
        }
        if (o.path.endsWith('/referrer/verification') && o.method == 'POST') {
          started = o.data as Map;
          current = verification('PENDING');
          return (201, current);
        }
        return (404, null);
      }),
    );
    final c = await pumpApp(
      tester,
      adapter: adapter,
      store: signedInStore(role: 'REFERRER'),
      settle: false,
    );
    await frames(tester);
    // a referrer without a confirmed company starts on the jobs; the code page opens from the profile / tabs
    c.read(routerProvider).push('/referrer/verification');
    await frames(tester);
    expect(find.text(en.t('verify.generate')), findsOneWidget);

    // type part of the name, then pick the existing company from the list
    await tester.enterText(field(en.t('verify.company')), 'acm');
    await frames(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Acme'));
    await frames(tester);
    await tester.enterText(field(en.t('verify.role')), 'Backend Engineer');
    await tester.tap(find.text(en.t('verify.generate')));
    await frames(tester);

    expect(started, {'companyId': 1, 'roleTitle': 'Backend Engineer', 'showRoleTitle': true});
    expect(find.text('482913'), findsOneWidget);
    expect(find.text(en.t('verify.copyAndOpen')), findsOneWidget);
    // the steps on LinkedIn, and the message as it will be sent
    expect(find.text(en.t('verify.howTo2')), findsOneWidget);
    expect(find.text('My ProLink verification code is 482913'), findsOneWidget);
    expect(find.textContaining('Code expires in'), findsOneWidget);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await tester.tap(find.text(en.t('m.common.copy')));
    await frames(tester);
    // LinkedIn refuses page messages under 25 characters, so the code goes inside a sentence
    expect(copied, 'My ProLink verification code is 482913');
    expect(copied!.length, greaterThanOrEqualTo(25));
    expect(find.text(en.t('verify.copied')), findsOneWidget);

    // the main button copies the same message and opens our LinkedIn page
    final launcher = FakeLauncher();
    final before = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = before);
    copied = null;
    await tester.pump(const Duration(seconds: 5)); // let the first toast go
    await tester.tap(find.text(en.t('verify.copyAndOpen')));
    await frames(tester);
    expect(copied, 'My ProLink verification code is 482913');
    expect(launcher.opened, ['https://www.linkedin.com/company/insider-referral']);
  });

  testWidgets('approved -> unlocks the referrer pages', (tester) async {
    // the profile still says pending until the screen has seen the approval, then it reloads the profile
    var approvalSeen = false;
    final adapter = FakeAdapter(
      withRefresh(role: 'REFERRER', (o) async {
        if (o.path.endsWith('/referrer/profile')) return (200, profile(approvalSeen ? 'VERIFIED' : 'PENDING_VERIFICATION'));
        if (o.path.endsWith('/referrer/verification')) {
          approvalSeen = true;
          return (200, verification('APPROVED'));
        }
        return (404, null);
      }),
    );
    final store = signedInStore(role: 'REFERRER')..referrerStatus = VerificationStatus.pendingVerification;
    final c = await pumpApp(tester, adapter: adapter, store: store, settle: false);
    await frames(tester);
    c.read(routerProvider).push('/referrer/verification');
    await frames(tester);

    expect(find.text(en.t('verify.status.APPROVED')), findsOneWidget);
    expect((c.read(sessionProvider) as SignedIn).referrerStatus, VerificationStatus.verified);

    await tester.tap(find.text(en.t('m.verify.goHome')));
    await frames(tester);
    expect(c.read(routerProvider).routerDelegate.currentConfiguration.uri.path, '/requests');
  });

  testWidgets('expired code -> explains and offers a new one', (tester) async {
    final adapter = FakeAdapter(
      withRefresh(role: 'REFERRER', (o) async {
        if (o.path.endsWith('/referrer/profile')) return (200, profile('PENDING_VERIFICATION'));
        if (o.path.endsWith('/referrer/verification')) return (200, verification('PENDING', expired: true));
        return (404, null);
      }),
    );
    final c = await pumpApp(
      tester,
      adapter: adapter,
      store: signedInStore(role: 'REFERRER'),
      settle: false,
    );
    await frames(tester);
    c.read(routerProvider).push('/referrer/verification');
    await frames(tester);
    expect(find.text(en.t('verify.expired')), findsOneWidget);
    expect(find.widgetWithText(FilledButton, en.t('verify.regenerate')), findsOneWidget);
  });
  testWidgets('LinkedIn step at sign-up: shows the steps and copies the full message, then opens our page', (tester) async {
    final adapter = FakeAdapter(
      withRefresh((o) async {
        if (o.path.endsWith('/me/linkedin')) {
          return (200, {'linkedinUrl': 'https://www.linkedin.com/in/mona', 'status': 'PENDING', 'check': verification('PENDING')});
        }
        return (404, null);
      }),
    );
    final c = await pumpApp(tester, adapter: adapter, store: signedInStore(), settle: false);
    await frames(tester);
    c.read(routerProvider).push('/account');
    await frames(tester);

    await tester.scrollUntilVisible(find.text(en.t('verify.copyAndOpen')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('482913'), findsOneWidget);
    expect(find.text(en.t('verify.howTo1')), findsOneWidget);
    expect(find.text('My ProLink verification code is 482913'), findsOneWidget);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    final launcher = FakeLauncher();
    final before = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = before);

    await tester.tap(find.text(en.t('verify.copyAndOpen')));
    await frames(tester);
    expect(copied, 'My ProLink verification code is 482913');
    expect(launcher.opened, ['https://www.linkedin.com/company/insider-referral']);
    expect(find.text(en.t('verify.copied')), findsOneWidget);
  });
}
