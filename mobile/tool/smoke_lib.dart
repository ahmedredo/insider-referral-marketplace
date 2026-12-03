// Shared helpers for the smoke scripts that run the app's Api class against a live dev backend.
// Prints step names only (no tokens or codes).
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:insider_referral/core/api/api.dart';
import 'package:insider_referral/core/api/api_error.dart';
import 'package:insider_referral/core/api/models.dart';

class Smoke {
  /// Usage: dart run tool/<script> [api base], default http://localhost:8090.
  Smoke(List<String> args) : base = args.isNotEmpty ? args.first : 'http://localhost:8090';

  final String base;
  final stamp = DateTime.now().millisecondsSinceEpoch % 100000000;
  int passed = 0;
  int _seq = 0;

  Dio client([String? token]) =>
      Dio(BaseOptions(baseUrl: base, headers: {'X-Client': 'mobile', if (token != null) 'Authorization': 'Bearer $token'}));

  late final anon = Api(client());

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

  /// Registers a user; the dev admin approves the account (business actions need an approved account).
  /// Returns an authenticated Api.
  Future<Api> newUser(Role role, String name, {bool bothRoles = false}) async {
    final t = await anon.register(
      RegisterRequest(
        email: 'smoke.${role.wire.toLowerCase()}${_seq++}.$stamp@test.dev',
        password: 'secret123',
        role: role,
        fullName: name,
        bothRoles: bothRoles,
      ),
    );
    await approve(t.user.id);
    final api = Api(client(t.accessToken));
    tokenOf[api] = t.accessToken;
    return api;
  }

  /// The access token behind each user's Api (for the WebSocket check; never printed).
  final tokenOf = Expando<String>();

  /// The dev admin approves the account (what our team does after reviewing a new sign-up).
  Future<void> approve(int userId) async => (await admin()).post<dynamic>('/api/v1/admin/users/$userId/approve');

  Dio? _admin;

  /// One admin login per run (login is rate limited).
  Future<Dio> admin() async => _admin ??= client((await anon.login('admin@local.test', 'admin12345')).accessToken);

  /// A referrer whose work check (company + LinkedIn code) the dev admin approved.
  Future<Api> newVerifiedReferrer(String company, String roleTitle) async {
    final api = await newUser(Role.referrer, 'Smoke Referrer');
    final v = await api.startVerification(
      companyName: company,
      roleTitle: roleTitle,
      linkedinUrl: 'https://www.linkedin.com/in/smoke-$stamp-${_seq++}',
    );
    final adminDio = await admin();
    await adminDio.post<dynamic>('/api/v1/admin/verifications/${v.id}/approve');
    check((await api.getReferrerProfile()).verified, 'referrer verified by the admin');
    return api;
  }
}
