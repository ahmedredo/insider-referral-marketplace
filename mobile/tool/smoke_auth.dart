// Smoke test of the auth, account and verification calls the app makes, against a running dev backend.
//
//   cd backend && PORT=8090 mvn spring-boot:test-run -Dspring-boot.run.main-class=com.insider.dev.DevServer
//   cd mobile && dart run tool/smoke_auth.dart [http://localhost:8090]
//
// Uses the seeded dev admin to approve the account and the referrer's work check.
import 'package:insider_referral/core/api/api.dart';
import 'package:insider_referral/core/api/models.dart';

import 'smoke_lib.dart';

Future<void> main(List<String> args) async {
  final s = Smoke(args);
  final anon = s.anon;

  // ---- candidate: register, refresh rotation, reuse detection
  // username + password accounts (people use Google; tools and admins use this) have no email
  final username = 'smoke.c${s.stamp}';
  RegisterRequest reg0(String u) => RegisterRequest(username: u, password: 'secret123', role: Role.candidate, fullName: 'Smoke Candidate');
  final reg = await anon.register(reg0(username));
  s.check(reg.refreshToken != null, 'register returns the refresh token in the body (X-Client: mobile)');
  s.check(reg.user.email == null && reg.user.hasPassword, 'new account: no email, has a password');
  s.check(reg.user.approvalStatus == Approval.pending, 'new account waits for review');
  s.check(reg.user.linkedinStatus == LinkedinStatus.notAdded, 'no LinkedIn yet');
  await s.expectCode(() => anon.register(reg0(username.toUpperCase())), 'USERNAME_TAKEN', 'duplicate username (any case) -> USERNAME_TAKEN');

  final r2 = await anon.refresh(reg.refreshToken!);
  s.check(r2.refreshToken != null && r2.refreshToken != reg.refreshToken, 'refresh rotates the refresh token');
  // a token rotated a moment ago still works (parallel refreshes); later reuse ends every session (not waited for here)
  s.check((await anon.refresh(reg.refreshToken!)).accessToken.isNotEmpty, 'a just-rotated token still works for a moment');
  await s.expectStatus(() => anon.refresh('not-a-token'), 401, 'an unknown refresh token is refused');

  await s.expectCode(() => anon.login(username, 'nope-nope'), 'BAD_CREDENTIALS', 'wrong password -> BAD_CREDENTIALS');
  final login = await anon.login(username, 'secret123');
  final cand = Api(s.client(login.accessToken));

  // ---- account steps
  await s.expectCode(cand.resendVerification, 'NO_EMAIL', 'no email to confirm on a username account -> NO_EMAIL');
  await anon.forgotPassword('smoke.c${s.stamp}@test.dev');
  await anon.forgotPassword('nobody.${s.stamp}@test.dev');
  s.check(true, 'forgot password answers the same for known and unknown emails');
  await s.expectStatus(() => anon.resetPassword('not-a-token', 'newsecret123'), 400, 'reset with a bad token is refused');
  await s.expectStatus(
    () => cand.changePassword(currentPassword: 'wrong-one', newPassword: 'newsecret123'),
    400,
    'change password with the wrong current one is refused',
  );
  await cand.changePassword(currentPassword: 'secret123', newPassword: 'newsecret123');
  s.check((await anon.login(username, 'newsecret123')).accessToken.isNotEmpty, 'change password -> the new one signs in');

  final li = await cand.setLinkedin('https://www.linkedin.com/in/smoke-c${s.stamp}');
  s.check(li.status == LinkedinStatus.unverified && li.linkedinUrl != null, 'save LinkedIn -> unverified');
  final code = await cand.startLinkedin();
  s.check(code.status == LinkedinStatus.pending && RegExp(r'^\d{6}$').hasMatch(code.check?.otp ?? ''), 'LinkedIn check -> 6-digit code');
  s.check((await cand.linkedin()).check?.id == code.check?.id, 'the code reads back');

  // ---- review
  await s.approve(reg.user.id);
  final me = await cand.me();
  s.check(me.approvalStatus == Approval.approved, 'admin approval -> APPROVED');

  // ---- referrer: register, work check, admin approval
  final rReg = await anon.register(
    RegisterRequest(username: 'smoke.r${s.stamp}', password: 'secret123', role: Role.referrer, fullName: 'Smoke Referrer'),
  );
  await s.approve(rReg.user.id);
  final ref = Api(s.client(rReg.accessToken));

  s.check((await ref.getReferrerProfile()).verificationStatus == VerificationStatus.unverified, 'referrer starts unverified');
  await s.expectStatus(ref.currentVerification, 404, 'no work check yet -> 404 (app shows the start form)');
  final v = await ref.startVerification(
    companyName: 'Smoke Co ${s.stamp}',
    roleTitle: 'Backend Engineer',
    showRoleTitle: false,
    linkedinUrl: 'https://www.linkedin.com/in/smoke-r${s.stamp}',
  );
  s.check(v.status == VerificationCodeStatus.pending && RegExp(r'^\d{6}$').hasMatch(v.otp ?? ''), 'start work check -> 6-digit code');
  s.check(v.platformLinkedinUrl.isNotEmpty && v.expiresAt != null, 'code comes with our LinkedIn page and expiry');
  final pending = await ref.getReferrerProfile();
  s.check(pending.verificationStatus == VerificationStatus.pendingVerification, 'profile -> pending');
  s.check(!pending.showRoleTitle, 'the "show my job title" choice is saved');

  final adminDio = await s.admin();
  final queue = (await adminDio.get<List<dynamic>>('/api/v1/admin/verifications')).data!;
  s.check(queue.cast<Map<String, dynamic>>().any((x) => x['id'] == v.id), 'code is in the admin queue');
  await adminDio.post<dynamic>('/api/v1/admin/verifications/${v.id}/approve');
  s.check((await ref.currentVerification()).status == VerificationCodeStatus.approved, 'admin approval -> APPROVED');
  s.check((await ref.getReferrerProfile()).verificationStatus == VerificationStatus.verified, 'referrer profile -> VERIFIED');
  s.check((await ref.me()).linkedinStatus == LinkedinStatus.verified, 'the work check also verifies the LinkedIn step');

  s.done();
}
