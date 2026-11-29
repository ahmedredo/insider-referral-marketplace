import 'package:flutter/services.dart';

import '../../core/api/api_error.dart';
import '../../core/i18n/i18n.dart';

/// Arabic-Indic (٠١٢…) and Persian (۰۱۲…) digits -> ASCII, so pasted or typed numbers work either way.
String normalizeDigits(String s) {
  final b = StringBuffer();
  for (final c in s.runes) {
    if (c >= 0x0660 && c <= 0x0669) {
      b.writeCharCode(c - 0x0660 + 0x30);
    } else if (c >= 0x06F0 && c <= 0x06F9) {
      b.writeCharCode(c - 0x06F0 + 0x30);
    } else {
      b.writeCharCode(c);
    }
  }
  return b.toString();
}

/// Keeps ASCII digits only (after normalising Arabic digits), up to [max].
class DigitsOnlyFormatter extends TextInputFormatter {
  DigitsOnlyFormatter({this.max});

  final int? max;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = normalizeDigits(newValue.text).replaceAll(RegExp(r'[^0-9]'), '');
    if (max != null && digits.length > max!) digits = digits.substring(0, max);
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}

/// Backend error codes that belong to one input.
const _codeToField = {
  'EMAIL_TAKEN': 'email',
  'PHONE_TAKEN': 'phone',
  'INVALID_PHONE': 'phone',
  'LINKEDIN_TAKEN': 'linkedinUrl',
  'INVALID_LINKEDIN_URL': 'linkedinUrl',
  'OTP_INVALID': 'code',
  'OTP_EXPIRED': 'code',
  'OTP_NOT_FOUND': 'code',
  'INSTAPAY_REQUIRED': 'instapayNumber',
};

/// Server error for [field], shown under that input (localized where we can).
String? fieldError(Object? error, String field, I18n t) {
  if (error == null) return null;
  final e = ApiError.of(error);
  if (_codeToField[e.code] == field) return t.error(e);
  final msg = e.fields[field];
  if (msg == null) return null;
  // server validation messages are English; prefer our own text for the field
  return t.has('m.val.$field') ? t.t('m.val.$field') : msg;
}

/// Form-level message, or null when the error is already shown under an input.
String? formError(Object? error, I18n t) {
  if (error == null) return null;
  final e = ApiError.of(error);
  if (_codeToField.containsKey(e.code)) return null;
  return t.error(e);
}

// ---- client-side checks (the server validates again)

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _egMobile = RegExp(r'^(\+?20|0020)?0?1[0125]\d{8}$');
final _linkedin = RegExp(r'^(https?://)?([a-z]{2,3}\.)?linkedin\.com/in/[^/\s]+/?$', caseSensitive: false);

String? validateRequired(String? v, I18n t) => (v ?? '').trim().isEmpty ? t.t('m.val.required') : null;

String? validateEmail(String? v, I18n t) => validateRequired(v, t) ?? (_email.hasMatch(v!.trim()) ? null : t.t('m.val.email'));

String? validatePassword(String? v, I18n t) => (v ?? '').length < 8 ? t.t('m.val.password') : null;

String? validatePhone(String? v, I18n t) =>
    validateRequired(v, t) ?? (_egMobile.hasMatch(normalizeDigits(v!).replaceAll(RegExp(r'[\s-]'), '')) ? null : t.t('m.val.phone'));

String? validateLinkedin(String? v, I18n t) => validateRequired(v, t) ?? (_linkedin.hasMatch(v!.trim()) ? null : t.t('m.val.linkedinUrl'));
