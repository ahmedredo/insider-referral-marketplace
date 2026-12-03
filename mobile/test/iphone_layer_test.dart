import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/paths.dart';
import 'package:insider_referral/ios/iphone.dart';
import 'package:insider_referral/ios/iphone_widgets.dart';
import 'package:insider_referral/ios/quick_actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('quick actions open the tabs of the shared app', () {
    expect(QuickActions.pathFor('jobs'), Paths.opportunities);
    expect(QuickActions.pathFor('requests'), Paths.requests);
    expect(QuickActions.pathFor('chats'), Paths.chats);
    expect(QuickActions.pathFor('alerts'), Paths.notifications);
    expect(QuickActions.pathFor('something-else'), isNull);
  });

  test('Hide My Email addresses are recognised', () {
    expect(isAppleRelayEmail('x7k2@PrivateRelay.AppleID.com'), isTrue);
    expect(isAppleRelayEmail('sara@icloud.com'), isFalse);
    expect(isAppleRelayEmail(null), isFalse);
  });

  group('the iPhone channel', () {
    const channel = MethodChannel('insider/iphone');
    final calls = <MethodCall>[];
    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'appleCredentialState' => 'revoked',
          'share' || 'openMail' => true,
          'takeLaunchQuickAction' => 'chats',
          _ => null,
        };
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    test('passes the arguments iOS expects', () async {
      final p = IPhone(channel);
      expect(await p.appleCredentialState('001234.abcd'), 'revoked');
      expect(await p.share(text: 'Backend at Acme', url: 'https://jobs.acme.test/1'), isTrue);
      expect(await p.openMail(), isTrue);
      expect(await p.takeLaunchQuickAction(), 'chats');
      expect(calls[0].arguments, {'userId': '001234.abcd'});
      expect(calls[1].arguments, {'text': 'Backend at Acme', 'url': 'https://jobs.acme.test/1'});
    });

    test('a missing iOS side is not an error', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      final p = IPhone(channel);
      expect(await p.appleCredentialState('x'), 'unknown');
      expect(await p.openMail(), isFalse);
      expect(await p.takeLaunchQuickAction(), isNull);
    });
  });
}
