import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/core/api/api_error.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/config.dart';
import 'package:insider_referral/core/i18n/i18n.dart';
import 'package:insider_referral/core/privacy.dart';

Map<String, String> _read(String file) =>
    (jsonDecode(File('assets/i18n/$file').readAsStringSync()) as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));

void main() {
  final dicts = Dictionaries(ar: _read('ar.json'), en: _read('en.json'));
  final ar = I18n(Lang.ar, dicts);
  final en = I18n(Lang.en, dicts);

  group('translations', () {
    test('Arabic and English have exactly the same keys', () {
      expect(dicts.ar.keys.toSet().difference(dicts.en.keys.toSet()), isEmpty, reason: 'missing in en.json');
      expect(dicts.en.keys.toSet().difference(dicts.ar.keys.toSet()), isEmpty, reason: 'missing in ar.json');
    });

    test('mobile-only files have the same keys too', () {
      expect(_read('ar.mobile.json').keys.toSet(), _read('en.mobile.json').keys.toSet());
    });

    test('every placeholder in a string exists in both languages', () {
      final p = RegExp(r'\{(\w+)\}');
      for (final key in dicts.en.keys) {
        Set<String> names(String s) => p.allMatches(s).map((m) => m[1]!).toSet();
        expect(names(dicts.ar[key]!), names(dicts.en[key]!), reason: key);
      }
    });

    test(
      'generated files are up to date with the web dictionaries',
      () {
        final result = Process.runSync('node', ['tool/sync_i18n.js']);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(dicts.ar, _read('ar.json'), reason: 'run node tool/sync_i18n.js and commit the result');
      },
      skip: Process.runSync('node', ['--version']).exitCode != 0 ? 'node not installed' : null,
    );

    test('every text key the app uses exists (catches keys removed from the web dictionaries)', () {
      final used = <String>{};
      final literal = RegExp(r'''\bt(?:\.t)?\(\s*'([a-zA-Z0-9_.]+)'[,)]''');
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        for (final m in literal.allMatches(f.readAsStringSync())) {
          used.add(m[1]!);
        }
      }
      expect(used.length, greaterThan(100), reason: 'the scan should find the app keys');
      final missing = used.where((k) => !dicts.en.containsKey(k) || !dicts.ar.containsKey(k)).toList()..sort();
      expect(missing, isEmpty);
    });

    test('parameters, fallback and direction', () {
      expect(en.t('opp.remaining', {'n': 3}), '3 spots left');
      expect(en.t('no.such.key'), 'no.such.key');
      expect(ar.direction.name, 'rtl');
      expect(en.direction.name, 'ltr');
    });

    test('error codes: translated text when known, server message otherwise', () {
      expect(en.error(const ApiError(status: 409, code: 'NOT_ENOUGH_POINTS', message: 'raw')), dicts.en['err.NOT_ENOUGH_POINTS']);
      expect(ar.error(const ApiError(status: 409, code: 'NOT_ENOUGH_POINTS')), dicts.ar['err.NOT_ENOUGH_POINTS']);
      expect(en.error(const ApiError(status: 409, code: 'SOMETHING_NEW', message: 'Server says no')), 'Server says no');
      expect(en.error(const ApiError(network: true)), dicts.en['err.network']);
      expect(en.error(StateError('x')), dicts.en['err.generic']);
    });
  });

  group('privacy', () {
    PublicReferrer referrer({required bool anonymous}) => PublicReferrer.fromJson({
      'displayName': 'Mona Ali',
      'anonymous': anonymous,
      'roleTitle': 'Backend Engineer',
      'photoFileId': 9,
      'linkedinUrl': 'https://www.linkedin.com/in/mona',
    });

    test('anonymous referrers never show name, photo or LinkedIn, even if the server sent them', () {
      final r = referrer(anonymous: true);
      expect(referrerLabel(r, ar), 'مجهول · Backend Engineer');
      expect(referrerLabel(r, en), 'Anonymous · Backend Engineer');
      expect(referrerLabel(r, en), isNot(contains('Mona')));
      expect(referrerPhotoId(r), isNull);
      expect(referrerLinkedin(r), isNull);
    });

    test('a missing anonymous flag is treated as anonymous', () {
      final r = PublicReferrer.fromJson({'displayName': 'Mona Ali', 'roleTitle': 'QA'});
      expect(referrerLabel(r, en), 'Anonymous · QA');
    });

    test('public referrers show their name', () {
      final r = referrer(anonymous: false);
      expect(referrerLabel(r, en), 'Mona Ali');
      expect(referrerPhotoId(r), 9);
    });

    test('chat senders: roles only, admins are "Platform team"', () {
      ChatMessage m(String role, {bool mine = false}) =>
          ChatMessage.fromJson({'id': 1, 'requestId': 2, 'senderRole': role, 'mine': mine, 'createdAt': '2026-01-01T00:00:00Z'});
      expect(chatSenderLabel(m('ADMIN'), en), 'Platform team');
      expect(chatSenderLabel(m('ADMIN'), ar), 'فريق المنصة');
      expect(chatSenderLabel(m('REFERRER', mine: true), en), 'You');
    });
  });

  group('models & config', () {
    test('enum wire names', () {
      expect(RequestStatus.underReview.wire, 'UNDER_REVIEW');
      expect(FilePurpose.chatAttachment.wire, 'CHAT_ATTACHMENT');
      expect(RequestView.fromJson({'status': 'INTERVIEW_SCHEDULED'}).status, RequestStatus.interviewScheduled);
      expect(RequestView.fromJson({'status': 'FROM_THE_FUTURE'}).status, RequestStatus.unknown);
    });

    test('notification payload and deep link', () {
      final n = AppNotification.fromJson({
        'id': 1,
        'type': 'NEW_REQUEST',
        'payloadJson': '{"link":"/requests/42","opportunityTitle":"Backend"}',
        'createdAt': '2026-01-01T10:00:00Z',
      });
      expect(n.link, '/requests/42');
      expect(n.read, isFalse);
    });

    test('signed file URLs: absolute kept, dev paths resolved against the API host', () {
      expect(
        AppConfig.resolveFileUrl('https://s3.example.com/b/k?sig=1', 'http://10.0.2.2:8090').toString(),
        'https://s3.example.com/b/k?sig=1',
      );
      expect(
        AppConfig.resolveFileUrl('/dev-files?key=cv%2F1.pdf', 'http://10.0.2.2:8090').toString(),
        'http://10.0.2.2:8090/dev-files?key=cv%2F1.pdf',
      );
    });

    test('websocket url follows the API base', () {
      expect(AppConfig.wsUrlFor('http://10.0.2.2:8090'), 'ws://10.0.2.2:8090/ws');
      expect(AppConfig.wsUrlFor('https://referral.example.com'), 'wss://referral.example.com/ws');
      expect(AppConfig.wsUrlFor('https://example.com/api/'), 'wss://example.com/api/ws');
    });
  });
}
