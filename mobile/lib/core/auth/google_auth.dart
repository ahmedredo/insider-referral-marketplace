import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../api/api_error.dart';
import 'session.dart';

/// Who Google says the person is: the ID token for the server, plus email and name to prefill sign-up.
class GoogleIdentity {
  const GoogleIdentity({required this.idToken, required this.email, this.name});

  final String idToken, email;
  final String? name;
}

/// A new Google account that still has to finish the sign-up form. Memory only: the ID token is short-lived and
/// never stored.
final pendingGoogleProvider = StateProvider<GoogleIdentity?>((ref) => null);

/// The server's Google client id, or null when "Continue with Google" is off there (the button is hidden, like on
/// the website). Unknown (offline) counts as off.
final googleClientIdProvider = FutureProvider<String?>((ref) async {
  try {
    final id = await ref.read(apiProvider).googleConfig();
    return id == null || id.isEmpty ? null : id;
  } catch (_) {
    return null;
  }
});

/// "Continue with Google": the phone's Google account picker (google_sign_in); the server verifies the ID token.
/// Returns null when the person cancels.
class GoogleAuth {
  GoogleAuth(this.ref);

  final Ref ref;
  Future<void>? _init;

  Future<GoogleIdentity?> pick(BuildContext context) async {
    final clientId = await ref.read(googleClientIdProvider.future);
    if (clientId == null) throw const ApiError(status: 400, code: 'GOOGLE_DISABLED');
    final google = GoogleSignIn.instance;
    await (_init ??= google.initialize(serverClientId: clientId));
    try {
      final account = await google.authenticate();
      final token = account.authentication.idToken;
      if (token == null) throw const ApiError(status: 401, code: 'GOOGLE_TOKEN_INVALID');
      return GoogleIdentity(idToken: token, email: account.email, name: account.displayName);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw const ApiError(status: 401, code: 'GOOGLE_TOKEN_INVALID');
    }
  }

  /// Forget the Google account on this phone (after logging out), so the next sign-in can pick another one.
  Future<void> forget() async {
    if (_init == null) return;
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }
}

final googleAuthProvider = Provider<GoogleAuth>((ref) => GoogleAuth(ref));
