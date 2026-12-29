import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../api/api_error.dart';

/// English (the default) or Arabic (right-to-left); picked in Settings.
enum Lang {
  ar('العربية'),
  en('English');

  const Lang(this.label);

  /// The language's own name, the same in both languages.
  final String label;

  TextDirection get direction => this == Lang.ar ? TextDirection.rtl : TextDirection.ltr;
  Locale get locale => Locale(name);

  static Lang parse(String? s) => s == ar.name ? ar : en;
}

/// English is generated from the web app by `node tool/sync_i18n.js`; Arabic is written by hand in ar.json.
class Dictionaries {
  const Dictionaries({required this.ar, required this.en});

  final Map<String, String> ar, en;

  Map<String, String> of(Lang lang) => lang == Lang.ar ? ar : en;

  static Future<Dictionaries> load(AssetBundle bundle) async {
    Future<Map<String, String>> read(Lang lang) async {
      final raw = jsonDecode(await bundle.loadString('assets/i18n/${lang.name}.json')) as Map<String, dynamic>;
      return raw.map((k, v) => MapEntry(k, '$v'));
    }

    return Dictionaries(ar: await read(Lang.ar), en: await read(Lang.en));
  }
}

/// Translation + locale-aware formatting for the current language.
class I18n {
  I18n(this.lang, this._dicts);

  final Lang lang;
  final Dictionaries _dicts;

  static final _param = RegExp(r'\{(\w+)\}');
  static final _latin = RegExp(r'[A-Za-z]');

  bool get isAr => lang == Lang.ar;
  TextDirection get direction => lang.direction;

  /// `t('opp.remaining', {'n': 3})`. Falls back to English, then to the key itself.
  String t(String key, [Map<String, Object?>? params]) {
    final dict = _dicts.of(lang);
    final s = (isAr && params != null ? _arabicPlural(dict, key, params) : null) ?? dict[key] ?? _dicts.en[key] ?? key;
    if (params == null) return s;
    return s.replaceAllMapped(_param, (m) => _value(params[m[1]]));
  }

  /// Arabic counts change the noun: 1 دقيقة واحدة, 2 دقيقتين, 3-10 دقائق, 11+ دقيقة. Keys that need it have `#zero`,
  /// `#one`, `#two` and `#few` wordings next to the plain one (11 and more); any that are missing use the plain one.
  static String? _arabicPlural(Map<String, String> dict, String key, Map<String, Object?> params) {
    final n = num.tryParse('${params['n'] ?? params['count'] ?? params['days'] ?? ''}');
    if (n == null) return null;
    final form = switch (n) {
      0 => 'zero',
      1 => 'one',
      2 => 'two',
      _ when n % 100 >= 3 && n % 100 <= 10 => 'few',
      _ => null,
    };
    return form == null ? null : dict['$key#$form'];
  }

  /// In Arabic sentences, English names ("C++ Developer") are isolated so their words and symbols keep their order.
  String _value(Object? v) {
    final s = '${v ?? ''}';
    return isAr && _latin.hasMatch(s) ? '\u2068$s\u2069' : s;
  }

  bool has(String key) => _dicts.of(lang).containsKey(key) || _dicts.en.containsKey(key);

  /// A job category from the server in this language ([kind]: field, spec or industry). Categories the admins added
  /// later have no translation here and keep the server's name.
  String category(String kind, String code, String name) => _dicts.of(lang)['cat.$kind.$code'] ?? name;

  /// Egypt's cities: the English name (what jobs store and the server searches) and the name to show. The biggest
  /// come first, as in the website's en-cities.ts; the rest are A to Z in this language.
  late final List<({String name, String label})> cities = () {
    final all = [
      for (final MapEntry(:key, :value) in _dicts.en.entries)
        if (key.startsWith('city.')) (name: value, label: _dicts.of(lang)[key] ?? value),
    ];
    final main = all.take(mainCities).toList();
    final rest = all.skip(mainCities).toList();
    if (isAr) rest.sort((a, b) => _alef(a.label).compareTo(_alef(b.label)));
    return [...main, ...rest];
  }();

  /// How many of [cities] are the biggest ones, shown at the top.
  static const mainCities = 15;

  /// أ إ آ sort as ا.
  static String _alef(String s) => s.replaceAll(RegExp('[أإآ]'), 'ا');

  late final Map<String, String> _cityLabels = {for (final c in cities) c.name.toLowerCase(): c.label};

  /// A job's location in this language when it's one of [cities]; anything else as it was typed.
  String city(String location) => _cityLabels[location.trim().toLowerCase()] ?? location;

  /// "Backend Engineer · Nokia · 1 Nov 2026", without the empty parts. In Arabic each part is isolated: otherwise the
  /// day number of a date moves over to the English name before it.
  String dots(Iterable<String?> parts) =>
      parts.whereType<String>().where((s) => s.isNotEmpty).map((s) => isAr ? '\u2068$s\u2069' : s).join(' · ');

  /// "a, b, c" with this language's comma.
  String list(Iterable<String> items) => items.join(isAr ? '، ' : ', ');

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
    return (f..useNativeDigits = false).format(d.toLocal());
  }

  String time(DateTime? d) => d == null ? '' : (DateFormat.jm(_dateLocale)..useNativeDigits = false).format(d.toLocal());

  // 0-9 in both languages: prices, codes and InstaPay numbers then look the same everywhere
  String get _dateLocale => isAr ? 'ar_EG' : 'en_GB';

  String number(num? n) => n == null ? '' : NumberFormat('#,##0.##', _numLocale).format(n);

  String money(num? n) => n == null ? '' : '${number(n)}\u00a0${t('common.egp')}';

  /// A referral's fee: "Free" for 0 (a free referral), otherwise the amount in EGP.
  String price(num? n) => n == 0 ? t('common.free') : money(n);

  /// [key], or its `.free` wording for a free referral when there is one.
  String freeKey(String key, bool free) => free && has('$key.free') ? '$key.free' : key;
}
