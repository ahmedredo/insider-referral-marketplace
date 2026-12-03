// Shared helpers for the smoke scripts that run the app's Api class against a live dev backend.
// Prints step names only (no tokens, phones or codes).
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:insider_referral/core/api/api.dart';
import 'package:insider_referral/core/api/api_error.dart';
import 'package:insider_referral/core/api/models.dart';

class Smoke {
  Smoke(List<String> args, {required String script}) {
    if (args.isEmpty) {
      stderr.writeln('usage: dart run tool/$script <backend log> [api base]');
      exit(64);
    }
    log = File(args[0]);
    base = args.length > 1 ? args[1] : 'http://localhost:8090';
  }

  late final File log;
  late final String base;
  final stamp = DateTime.now().millisecondsSinceEpoch % 100000000;
  int passed = 0;
  int _seq = 0;

  Dio client([String? token]) =>
      Dio(BaseOptions(baseUrl: base, headers: {'X-Client': 'mobile', if (token != null) 'Authorization': 'Bearer $token'}));

  late final anon = Api(client());

  /// A fresh unique Egyptian mobile number (prefix 010/011/012 + 8 digits).
  String phone(String prefix) => '$prefix${((stamp + _seq++ * 7919) % 100000000).toString().padLeft(8, '0')}';

  void check(bool ok, String what) {
    if (!ok) {
      stderr.writeln('FAIL  $what');
      exit(1);
    }
    passed++;
    stdout.writeln('ok    $what');
  }

  void done() => stdout.writeln('\nAll $passed checks passed.');

  Future<void> expectStatus(Future<Object?> Function() call, int status, String what) async {
    try {
      await call();
      check(false, '$what (call succeeded)');
    } on ApiError catch (e) {
      check(e.status == status, '$what${e.status == status ? '' : ' (got ${e.status} ${e.code})'}');
    }
  }

  Future<void> expectCode(Future<Object?> Function() call, String code, String what) async {
    try {
      await call();
      check(false, '$what (call succeeded)');
    } on ApiError catch (e) {
      check(e.code == code, '$what${e.code == code ? '' : ' (got ${e.code})'}');
    }
  }

  /// Sends an OTP, reads it from the backend log and verifies the phone.
  Future<void> verifyPhone(Api api, String phone, {bool checkWrongCode = true}) async {
    final before = await log.length();
    await api.sendPhoneOtp();
    String? code;
    for (var i = 0; i < 20 && code == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final fresh = await _readFrom(before);
      final line = fresh.split('\n').lastWhere((l) => l.contains('[DEV SMS]') && l.contains(phone.substring(3)), orElse: () => '');
      code = RegExp(r'\b(\d{6})\b').allMatches(line.split('[DEV SMS]').last).map((m) => m[1]).lastOrNull;
    }
    check(code != null, 'OTP SMS appears in the backend log');
    if (checkWrongCode) {
      await expectCode(() => api.verifyPhone(code == '000000' ? '111111' : '000000'), 'OTP_INVALID', 'wrong code -> OTP_INVALID');
    }
    final me = await api.verifyPhone(code!);
    check(me.phoneVerified, 'right code -> phone verified');
  }

  /// Registers a user and verifies their phone. Returns an authenticated Api.
  Future<Api> newUser(Role role, String name) async {
    final p = phone(role == Role.candidate ? '010' : '012');
    final t = await anon.register(
      RegisterRequest(
        email: 'smoke.${role.wire.toLowerCase()}${_seq++}.$stamp@test.dev',
        password: 'secret123',
        role: role,
        fullName: name,
        phone: p,
        linkedinUrl: 'https://www.linkedin.com/in/smoke-$stamp-${_seq++}',
        locale: 'ar',
      ),
    );
    final api = Api(client(t.accessToken));
    await verifyPhone(api, p, checkWrongCode: false);
    return api;
  }

  Dio? _admin;

  /// One admin login per run (login is rate limited).
  Future<Dio> admin() async => _admin ??= client((await anon.login('admin@local.test', 'admin12345')).accessToken);

  /// A referrer whose LinkedIn verification the dev admin approved.
  Future<Api> newVerifiedReferrer(String company, String roleTitle) async {
    final api = await newUser(Role.referrer, 'Smoke Referrer');
    final v = await api.startVerification(company, roleTitle);
    final adminDio = await admin();
    await adminDio.post<dynamic>('/api/v1/admin/verifications/${v.id}/approve');
    check((await api.getReferrerProfile()).verified, 'referrer verified by the admin');
    return api;
  }

  Future<String> _readFrom(int offset) async {
    final raf = await log.open();
    try {
      await raf.setPosition(offset);
      return String.fromCharCodes(await raf.read(await log.length() - offset));
    } finally {
      await raf.close();
    }
  }
}
