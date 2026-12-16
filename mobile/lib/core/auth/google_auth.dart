import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../api/api_error.dart';
import '../config.dart';
import '../preferences.dart';
import 'session.dart';

/// Who signs in: Google, or Apple (iPhone).
enum SignInProvider { google, apple }

/// Who Google (or Apple) says the person is: the ID token for the server, plus email and name to prefill sign-up.
/// Apple may hide the email (then it's empty here) and shares the name only the first time.
class SignInIdentity {
  const SignInIdentity({required this.idToken, required this.email, this.name, this.provider = SignInProvider.google});

  final String idToken, email;
  final String? name;
  final SignInProvider provider;
}

/// A new Google / Apple account that still has to finish the sign-up form. Memory only: the ID token is short-lived
/// and never stored.
final pendingSignUpProvider = StateProvider<SignInIdentity?>((ref) => null);

/// The server's Google client id, or null when "Continue with Google" is off there (the button is hidden, like on
/// the website). When the server can't be reached the provider holds that error instead (so `valueOrNull` is null
/// and the button stays hidden), and [GoogleAuth.pick] asks again rather than reporting Google as off.
final googleClientIdProvider = FutureProvider<String?>((ref) async {
  final id = await ref.read(apiProvider).googleConfig();
  if (id == null || id.isEmpty) return null;
  // iOS needs its own client id (and URL scheme); without one the Google SDK would crash, so the button stays off
  if (!kIsWeb && Platform.isIOS && id != 'dev' && AppConfig.googleIosClientId.isEmpty) return null;
  return id;
});

/// "Continue with Google": the phone's Google account picker (google_sign_in); the server verifies the ID token.
/// Returns null when the person cancels.
class GoogleAuth {
  GoogleAuth(this.ref);

  final Ref ref;
  Future<void>? _init;

  /// Web: who signed in through Google's button, waiting for the screen to use it ([pick] takes it once).
  SignInIdentity? _webPicked;
  final _webPicks = StreamController<void>.broadcast();

  /// Web: fires when someone signs in through Google's button; the screen then calls [pick] as if its own button
  /// had been tapped.
  Stream<void> get webPicks => _webPicks.stream;

  /// Web: gets Google ready so its button can be shown. Returns false when Google is off or simulated ("dev": the
  /// app's own button and sheet are used then).
  Future<bool> prepareWeb() async {
    final clientId = await ref.read(googleClientIdProvider.future);
    if (clientId == null || clientId == 'dev') return false;
    await _initialize(clientId);
    return true;
  }

  Future<void> _initialize(String clientId) => _init ??= () async {
    final google = GoogleSignIn.instance;
    await google.initialize(
      clientId: kIsWeb ? clientId : (Platform.isIOS ? AppConfig.googleIosClientId : null),
      serverClientId: kIsWeb ? null : clientId,
    );
    if (kIsWeb) {
      google.authenticationEvents.listen((e) {
        if (e is! GoogleSignInAuthenticationEventSignIn) return;
        final token = e.user.authentication.idToken;
        if (token == null) return;
        _webPicked = SignInIdentity(idToken: token, email: e.user.email, name: e.user.displayName);
        _webPicks.add(null);
      }, onError: (_) {});
    }
  }();

  Future<SignInIdentity?> pick(BuildContext context) async {
    String? clientId;
    try {
      clientId = await ref.read(googleClientIdProvider.future);
    } catch (_) {
      // The config couldn't be loaded earlier (offline at app start, a timeout): ask the server again now. If it
      // still can't be reached, the person sees the connection error, not "Google isn't available".
      ref.invalidate(googleClientIdProvider);
      clientId = await ref.read(googleClientIdProvider.future);
    }
    if (clientId == null) throw const ApiError(status: 400, code: 'GOOGLE_DISABLED');
    // "dev": the server simulates Google (local dev server, or GOOGLE_TEST_MODE): any email and name
    if (clientId == 'dev') {
      if (!context.mounted) return null;
      return _devSheet(context);
    }
    final google = GoogleSignIn.instance;
    await _initialize(clientId);
    if (kIsWeb) {
      // the browser signed in through Google's button; null when nobody did
      final picked = _webPicked;
      _webPicked = null;
      return picked;
    }
    try {
      final account = await google.authenticate();
      final token = account.authentication.idToken;
      if (token == null) throw const ApiError(status: 401, code: 'GOOGLE_TOKEN_INVALID');
      return SignInIdentity(idToken: token, email: account.email, name: account.displayName);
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

  Future<SignInIdentity?> _devSheet(BuildContext context) => showDevSignInSheet(context, SignInProvider.google);
}

/// The test servers' simulated sign-in (Google or Apple): asks for an email and a name.
Future<SignInIdentity?> showDevSignInSheet(BuildContext context, SignInProvider provider) =>
    showModalBottomSheet<SignInIdentity>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => DevSignInSheet(provider: provider),
    );

final googleAuthProvider = Provider<GoogleAuth>((ref) => GoogleAuth(ref));

/// Test servers only: Google / Apple is simulated, any email works (the server accepts `dev:EMAIL|NAME`).
class DevSignInSheet extends ConsumerStatefulWidget {
  const DevSignInSheet({super.key, this.provider = SignInProvider.google});

  final SignInProvider provider;

  @override
  ConsumerState<DevSignInSheet> createState() => _DevSignInSheetState();
}

class _DevSignInSheetState extends ConsumerState<DevSignInSheet> {
  final _email = TextEditingController();
  final _name = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    super.dispose();
  }

  void _go() {
    final email = _email.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) return;
    final name = _name.text.trim();
    Navigator.pop(
      context,
      SignInIdentity(idToken: 'dev:$email|$name', email: email, name: name.isEmpty ? null : name, provider: widget.provider),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    final apple = widget.provider == SignInProvider.apple;
    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t(apple ? 'm.auth.devApple.continue' : 'auth.dev.continue'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(t.t(apple ? 'm.auth.devApple.note' : 'auth.dev.note'), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            TextField(
              controller: _email,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              enableSuggestions: false,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: t.t(apple ? 'm.auth.devApple.email' : 'auth.dev.email'),
                hintText: apple ? 'sara@icloud.com' : 'sara@gmail.com',
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: t.t('auth.dev.name'), hintText: 'Sara Ali'),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _go(),
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _go, child: Text(t.t(apple ? 'm.auth.devApple.continue' : 'auth.dev.continue'))),
          ],
        ),
      ),
    );
  }
}
