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
  'USERNAME_TAKEN': 'username',
  'INVALID_USERNAME': 'username',
  'LINKEDIN_TAKEN': 'linkedinUrl',
  'INVALID_LINKEDIN_URL': 'linkedinUrl',
  'INSTAPAY_REQUIRED': 'instapayNumber',
  'JOB_LINK_REQUIRED': 'jobLink',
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

/// Same rule as the server (Normalizers.validUsername): 3-30 of letters, digits, "." and "_",
/// not starting or ending with "."; case doesn't matter (stored lowercase).
final usernamePattern = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9._]{1,28}[A-Za-z0-9_]$');
final _linkedin = RegExp(r'^(https?://)?([a-z]{2,3}\.)?linkedin\.com/in/[^/\s]+/?$', caseSensitive: false);

String? validateRequired(String? v, I18n t) => (v ?? '').trim().isEmpty ? t.t('m.val.required') : null;

String? validateUsername(String? v, I18n t) =>
    validateRequired(v, t) ?? (usernamePattern.hasMatch(v!.trim()) ? null : t.t('err.INVALID_USERNAME'));

String? validatePassword(String? v, I18n t) => (v ?? '').length < 8 ? t.t('m.val.password') : null;

String? validateLinkedin(String? v, I18n t) => validateRequired(v, t) ?? (_linkedin.hasMatch(v!.trim()) ? null : t.t('m.val.linkedinUrl'));
