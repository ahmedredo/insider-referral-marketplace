import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../api/api_error.dart';

enum Lang {
  ar,
  en;

  TextDirection get direction => this == Lang.ar ? TextDirection.rtl : TextDirection.ltr;
  Locale get locale => Locale(name);

  static Lang parse(String? s) => s == 'en' ? Lang.en : Lang.ar;
}

/// The AR/EN dictionaries, generated from the web app by `node tool/sync_i18n.js`.
class Dictionaries {
  const Dictionaries({required this.ar, required this.en});

  final Map<String, String> ar;
  final Map<String, String> en;

  Map<String, String> of(Lang l) => l == Lang.ar ? ar : en;

  static Future<Dictionaries> load(AssetBundle bundle) async {
    Future<Map<String, String>> read(String lang) async {
      final raw = jsonDecode(await bundle.loadString('assets/i18n/$lang.json')) as Map<String, dynamic>;
      return raw.map((k, v) => MapEntry(k, '$v'));
    }

    return Dictionaries(ar: await read('ar'), en: await read('en'));
  }
}

/// Translation + locale-aware formatting for the current language.
class I18n {
  I18n(this.lang, this._dicts);

  final Lang lang;
  final Dictionaries _dicts;

  static final _param = RegExp(r'\{(\w+)\}');

  bool get isAr => lang == Lang.ar;
  TextDirection get direction => lang.direction;

  /// `t('opp.remaining', {'n': 3})`. Falls back to English, then to the key itself.
  String t(String key, [Map<String, Object?>? params]) {
    final s = _dicts.of(lang)[key] ?? _dicts.en[key] ?? key;
    if (params == null) return s;
    return s.replaceAllMapped(_param, (m) => '${params[m[1]] ?? ''}');
  }

  bool has(String key) => _dicts.of(lang).containsKey(key) || _dicts.en.containsKey(key);

  /// Backend error -> what we show: translated `err.<code>` when we have it, else the server message.
  String error(Object err) {
    final e = ApiError.of(err);
    if (e.network) return t('err.network');
    final code = e.code;
    if (code != null && has('err.$code')) return t('err.$code');
    if (e.message != null && e.message!.isNotEmpty) return e.message!;
    return t('err.generic');
  }

  String get _numLocale => isAr ? 'ar_EG' : 'en_US';

  String date(DateTime? d, {bool withTime = true}) {
    if (d == null) return '';
    final f = withTime ? DateFormat.yMMMd(_dateLocale).add_jm() : DateFormat.yMMMd(_dateLocale);
    return f.format(d.toLocal());
  }

  String time(DateTime? d) => d == null ? '' : DateFormat.jm(_dateLocale).format(d.toLocal());

  String get _dateLocale => isAr ? 'ar_EG' : 'en_GB';

  String number(num? n) => n == null ? '' : NumberFormat('#,##0.##', _numLocale).format(n);

  String money(num? n) => n == null ? '' : '${number(n)} ${t('common.egp')}';
}
