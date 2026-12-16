import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../api/api_error.dart';

/// The app is English only, like the website.
enum Lang {
  en;

  TextDirection get direction => TextDirection.ltr;
  Locale get locale => const Locale('en');
}

/// The English dictionary, generated from the web app by `node tool/sync_i18n.js`.
class Dictionaries {
  const Dictionaries({required this.en});

  final Map<String, String> en;

  static Future<Dictionaries> load(AssetBundle bundle) async {
    final raw = jsonDecode(await bundle.loadString('assets/i18n/en.json')) as Map<String, dynamic>;
    return Dictionaries(en: raw.map((k, v) => MapEntry(k, '$v')));
  }
}

/// Translation + locale-aware formatting for the current language.
class I18n {
  I18n(this.lang, this._dicts);

  final Lang lang;
  final Dictionaries _dicts;

  static final _param = RegExp(r'\{(\w+)\}');

  TextDirection get direction => lang.direction;

  /// `t('opp.remaining', {'n': 3})`. Falls back to English, then to the key itself.
  String t(String key, [Map<String, Object?>? params]) {
    final s = _dicts.en[key] ?? key;
    if (params == null) return s;
    return s.replaceAllMapped(_param, (m) => '${params[m[1]] ?? ''}');
  }

  bool has(String key) => _dicts.en.containsKey(key);

  /// Backend error -> what we show: translated `err.<code>` when we have it, else the server message.
  String error(Object err) {
    final e = ApiError.of(err);
    if (e.network) return t('err.network');
    final code = e.code;
    if (code != null && has('err.$code')) return t('err.$code');
    if (e.message != null && e.message!.isNotEmpty) return e.message!;
    return t('err.generic');
  }

  static const _numLocale = 'en_US';

  String date(DateTime? d, {bool withTime = true}) {
    if (d == null) return '';
    final f = withTime ? DateFormat.yMMMd(_dateLocale).add_jm() : DateFormat.yMMMd(_dateLocale);
    return f.format(d.toLocal());
  }

  String time(DateTime? d) => d == null ? '' : DateFormat.jm(_dateLocale).format(d.toLocal());

  static const _dateLocale = 'en_GB';

  String number(num? n) => n == null ? '' : NumberFormat('#,##0.##', _numLocale).format(n);

  String money(num? n) => n == null ? '' : '${number(n)} ${t('common.egp')}';

  /// A referral's fee: "Free" for 0 (a free referral), otherwise the amount in EGP.
  String price(num? n) => n == 0 ? t('common.free') : money(n);

  /// [key], or its `.free` wording for a free referral when there is one.
  String freeKey(String key, bool free) => free && has('$key.free') ? '$key.free' : key;
}
