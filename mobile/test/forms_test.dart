import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/core/api/api_error.dart';
import 'package:insider_referral/features/common/forms.dart';

import 'support/app_harness.dart';

void main() {
  test('Arabic and Persian digits become ASCII', () {
    expect(normalizeDigits('٠١٠١٢٣٤٥٦٧٨'), '01012345678');
    expect(normalizeDigits('۰۱۲۳'), '0123');
    expect(normalizeDigits('abc 12'), 'abc 12');
  });

  test('code formatter keeps 6 ASCII digits', () {
    final f = DigitsOnlyFormatter(max: 6);
    final out = f.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: 'كود: ١٢٣ 456 789'));
    expect(out.text, '123456');
  });

  test('usernames follow the server rule (3-30 of letters, digits, . and _)', () {
    for (final ok in ['abc', 'Mona.Test', 'sara_ali1', 'a' * 30, '_x_']) {
      expect(validateUsername(ok, en), isNull, reason: ok);
    }
    for (final bad in ['ab', 'a' * 31, '.mona', 'mona.', 'mona test', 'a@b.com', 'منى', 'mo-na', '']) {
      expect(validateUsername(bad, en), isNotNull, reason: bad);
    }
    expect(validateUsername('mo-na', ar), ar.t('err.INVALID_USERNAME'));
  });

  test('LinkedIn and password checks', () {
    expect(validateLinkedin('https://www.linkedin.com/in/mona-ali', en), isNull);
    expect(validateLinkedin('linkedin.com/in/mona', en), isNull);
    expect(validateLinkedin('https://linkedin.com/company/acme', en), isNotNull);
    expect(validatePassword('1234567', en), isNotNull);
    expect(validatePassword('12345678', en), isNull);
  });

  test('server errors go under the matching input, everything else in the banner', () {
    const taken = ApiError(status: 409, code: 'USERNAME_TAKEN', message: 'taken');
    expect(fieldError(taken, 'username', en), en.t('err.USERNAME_TAKEN'));
    expect(fieldError(taken, 'password', en), isNull);
    expect(formError(taken, en), isNull);
    expect(fieldError(const ApiError(code: 'JOB_LINK_REQUIRED'), 'jobLink', en), en.t('err.JOB_LINK_REQUIRED'));

    const validation = ApiError(status: 400, code: 'VALIDATION_FAILED', fields: {'fullName': 'must not be blank', 'nickname': 'odd'});
    expect(fieldError(validation, 'fullName', ar), ar.t('m.val.fullName'), reason: 'our own localized text wins');
    expect(fieldError(validation, 'nickname', en), 'odd');
    expect(formError(validation, en), en.t('err.VALIDATION_FAILED'));

    expect(formError(const ApiError(status: 401, code: 'BAD_CREDENTIALS'), en), en.t('err.BAD_CREDENTIALS'));
  });
}
