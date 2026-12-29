import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/core/api/api_error.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/config.dart';
import 'package:insider_referral/core/i18n/i18n.dart';
import 'package:insider_referral/core/privacy.dart';
import 'package:intl/date_symbol_data_local.dart';

Map<String, String> _read(String file) =>
    (jsonDecode(File('assets/i18n/$file').readAsStringSync()) as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));

void main() {
  final dicts = Dictionaries(ar: _read('ar.json'), en: _read('en.json'));
  final en = I18n(Lang.en, dicts);
  final ar = I18n(Lang.ar, dicts);

  setUpAll(initializeDateFormatting);   // main() does this in the app

  group('translations', () {
    test('no escaped characters in the generated English file', () {
      expect(
        dicts.en.values.where((v) => RegExp(r'\u[0-9a-fA-F]{4}').hasMatch(v)),
        isEmpty,
        reason: 'sync_i18n.js must decode unicode escapes',
      );
    });

    test('everything the app shows has Arabic text (add new keys to assets/i18n/ar.json too)', () {
      final source = [
        for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) f.readAsStringSync(),
      ].join('\n');
      final literals = {for (final m in RegExp(r"'([a-zA-Z]\w*(?:\.\w+)+)'").allMatches(source)) m[1]!};
      // keys built in code: 'status.${...}', 'm.j.now.$who'
      final prefixes = {for (final m in RegExp(r"'([a-zA-Z]\w*\.[\w.]*)\$").allMatches(source)) m[1]!};
      expect(prefixes.length, greaterThan(20), reason: 'the scan should find the built keys');
      final shown = dicts.en.keys.where(
        // cat.*: the website's category admin; the app's own cat.<kind>.<code> names are only in ar.json
        (k) => !k.startsWith('cat.') && (literals.contains(k) || literals.contains(k.replaceFirst(RegExp(r'\.free$'), '')) || prefixes.any(k.startsWith)),
      );
      expect(shown.length, greaterThan(900));
      expect(shown.where((k) => !dicts.ar.containsKey(k)).toList(), isEmpty);
    });

    test("Egypt's cities: every one has an Arabic name, and searching one never finds another", () {
      expect(en.cities.length, greaterThan(250));
      expect(en.cities[I18n.mainCities - 1].name, 'Hurghada', reason: 'the last of the main cities');
      expect(en.cities[I18n.mainCities].name, '15th of May', reason: 'then A to Z');
      expect(ar.cities.map((c) => c.name).toSet(), en.cities.map((c) => c.name).toSet());
      expect(ar.cities.map((c) => c.label).toSet().length, ar.cities.length, reason: 'no Arabic name twice');
      for (final c in ar.cities) {
        expect(c.label, matches(RegExp('[\u0621-\u064A]')), reason: '${c.name} has no Arabic name');
      }
      // the server looks for the name inside the job's location; "Cairo" finding "New Cairo" is fine
      final names = [for (final c in en.cities) c.name.toLowerCase()];
      for (final a in names) {
        final inside = names.where((b) => b != a && b.contains(a) && !['new $a', 'west $a', '$a east'].contains(b));
        expect(inside, isEmpty, reason: 'searching "$a" would also find these');
      }
      expect(ar.city('Alexandria'), 'الإسكندرية');
      expect(ar.city('alexandria '), 'الإسكندرية');
      expect(ar.city('Dubai'), 'Dubai', reason: 'other places stay as typed');
      expect(en.city('Cairo'), 'Cairo');
    });

    test('Arabic texts keep the same {values} as the English ones, and no key is left over', () {
      Set<String> values(String s) => {for (final m in RegExp(r'\{(\w+)\}').allMatches(s)) m[1]!};
      final names = {'app.name', 'req.linkedin', 'setup.linkedinTitle', 'm.auth.linkedinHint'};
      for (final MapEntry(:key, :value) in dicts.ar.entries) {
        if (!names.contains(key)) expect(value, matches(RegExp('[\u0621-\u064A]')), reason: '$key is not Arabic');
        if (key.startsWith('cat.')) continue;   // category names: the English ones come from the server
        final base = dicts.en[key.split('#').first];
        expect(base, isNotNull, reason: '$key is not an English key any more');
        // a counted wording may spell the number out ("محترفان")
        if (key.contains('#')) {
          expect(values(base!), containsAll(values(value)), reason: key);
        } else {
          expect(values(value), values(base!), reason: key);
        }
      }
    });

    test('Arabic: right-to-left, counted nouns, 0-9 digits, English names isolated', () {
      expect(ar.direction.name, 'rtl');
      expect(Lang.parse(null), Lang.en);
      expect(Lang.parse('ar'), Lang.ar);
      expect([for (final n in [1, 2, 5, 11, 103]) ar.t('m.dur.minutes', {'n': ar.number(n)})],
          ['دقيقة واحدة', 'دقيقتين', '5 دقائق', '11 دقيقة', '103 دقائق']);
      expect(ar.t('opp.followCompany', {'company': 'Nokia'}), 'أخبرني بالوظائف الجديدة في \u2068Nokia\u2069');
      expect(ar.money(1500), '1,500\u00a0ج.م', reason: 'the amount and the currency stay on one line');
      final date = ar.date(DateTime(2026, 12, 28, 18, 5));
      expect(date, contains('ديسمبر'));
      expect(date, contains('28'));
      expect(date, isNot(matches(RegExp('[\u0660-\u0669]'))));
      expect(ar.list(['أ', 'ب']), 'أ، ب');
      expect(ar.dots(['Nokia', null, '', '1 نوفمبر']), '\u2068Nokia\u2069 · \u20681 نوفمبر\u2069');
      expect(en.dots(['Nokia', null, '1 Nov']), 'Nokia · 1 Nov');
      expect(ar.category('field', 'engineering', 'Engineering'), 'الهندسة');
      expect(ar.category('field', 'added-later', 'Added Later'), 'Added Later');
      expect(en.category('field', 'engineering', 'Engineering'), 'Engineering');
    });

    test('generated files are up to date with the web dictionaries', () {
      final result = Process.runSync('node', ['tool/sync_i18n.js']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(dicts.en, _read('en.json'), reason: 'run node tool/sync_i18n.js and commit the result');
    }, skip: Process.runSync('node', ['--version']).exitCode != 0 ? 'node not installed' : null);

    test('every text key the app uses exists (catches keys removed from the web dictionaries)', () {
      final used = <String>{};
      final literal = RegExp(r'''\bt(?:\.t)?\(\s*'([a-zA-Z0-9_.]+)'[,)]''');
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        for (final m in literal.allMatches(f.readAsStringSync())) {
          used.add(m[1]!);
        }
      }
      expect(used.length, greaterThan(100), reason: 'the scan should find the app keys');
      final missing = used.where((k) => !dicts.en.containsKey(k)).toList()..sort();
      expect(missing, isEmpty);
    });

    test('parameters, fallback and direction', () {
      expect(en.t('opp.remaining', {'n': 3}), '3 spots left');
      expect(en.t('no.such.key'), 'no.such.key');
      expect(en.direction.name, 'ltr');
    });

    test('error codes: translated text when known, server message otherwise', () {
      expect(en.error(const ApiError(status: 409, code: 'NOT_ENOUGH_POINTS', message: 'raw')), dicts.en['err.NOT_ENOUGH_POINTS']);
      expect(en.error(const ApiError(status: 409, code: 'SOMETHING_NEW', message: 'Server says no')), 'Server says no');
      expect(en.error(const ApiError(network: true)), dicts.en['err.network']);
      expect(en.error(StateError('x')), dicts.en['err.generic']);
    });
  });

  group('privacy', () {
    PublicReferrer referrer({required bool anonymous, String? name}) => PublicReferrer.fromJson({
      'displayName': name ?? 'Mona Ali',
      'anonymous': anonymous,
      'roleTitle': 'Backend Engineer',
      'photoFileId': 9,
      'linkedinUrl': 'https://www.linkedin.com/in/mona',
    });

    test('anonymous referrers show their nickname', () {
      final r = referrer(anonymous: true, name: 'Ginger Cat');
      expect(referrerLabel(r, en), 'Ginger Cat');
      // for anonymous referrers the server sends the nickname picture, never the real photo
      expect(referrerPhotoId(r), 9);
    });

    test('anonymous referrers without a nickname show "Anonymous · role" in the app language', () {
      expect(referrerLabel(referrer(anonymous: true, name: 'Anonymous Backend Engineer'), en), 'Anonymous · Backend Engineer');
      expect(referrerLabel(referrer(anonymous: true, name: ''), en), 'Anonymous · Backend Engineer');
    });

    test('a missing anonymous flag is treated as anonymous', () {
      final r = PublicReferrer.fromJson({'displayName': 'Anonymous QA', 'roleTitle': 'QA', 'linkedinUrl': 'https://www.linkedin.com/in/x'});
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
