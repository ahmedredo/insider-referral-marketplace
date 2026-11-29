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

  test('Egyptian mobile numbers', () {
    for (final ok in ['01012345678', '01112345678', '01212345678', '01512345678', '+201012345678', '٠١٠١٢٣٤٥٦٧٨']) {
      expect(validatePhone(ok, en), isNull, reason: ok);
    }
    for (final bad in ['0101234567', '01312345678', '12345', '']) {
      expect(validatePhone(bad, en), isNotNull, reason: bad);
    }
  });

  test('LinkedIn, email and password checks', () {
    expect(validateLinkedin('https://www.linkedin.com/in/mona-ali', en), isNull);
    expect(validateLinkedin('linkedin.com/in/mona', en), isNull);
    expect(validateLinkedin('https://linkedin.com/company/acme', en), isNotNull);
    expect(validateEmail('a@b.co', en), isNull);
    expect(validateEmail('a@b', en), isNotNull);
    expect(validatePassword('1234567', en), isNotNull);
    expect(validatePassword('12345678', en), isNull);
  });

  test('server errors go under the matching input, everything else in the banner', () {
    const taken = ApiError(status: 409, code: 'EMAIL_TAKEN', message: 'taken');
    expect(fieldError(taken, 'email', en), en.t('err.EMAIL_TAKEN'));
    expect(fieldError(taken, 'phone', en), isNull);
    expect(formError(taken, en), isNull);

    const validation = ApiError(status: 400, code: 'VALIDATION_FAILED', fields: {'phone': 'must not be blank', 'nickname': 'odd'});
    expect(fieldError(validation, 'phone', ar), ar.t('m.val.phone'), reason: 'our own localized text wins');
    expect(fieldError(validation, 'nickname', en), 'odd');
    expect(formError(validation, en), en.t('err.VALIDATION_FAILED'));

    expect(formError(const ApiError(status: 401, code: 'BAD_CREDENTIALS'), en), en.t('err.BAD_CREDENTIALS'));
  });
}
