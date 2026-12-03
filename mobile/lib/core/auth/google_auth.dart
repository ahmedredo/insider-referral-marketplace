import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../api/api_error.dart';
import '../preferences.dart';
import 'session.dart';

/// Who Google says the person is: the ID token for the server, plus email and name to prefill sign-up.
class GoogleIdentity {
  const GoogleIdentity({required this.idToken, required this.email, this.name});

  final String idToken, email;
  final String? name;
}

/// A new Google account that still has to choose what to do and fill in the sign-up page. Memory only: the ID
/// token is short-lived and never stored.
final pendingGoogleProvider = StateProvider<GoogleIdentity?>((ref) => null);

/// "Continue with Google": asks the server for its Google client id, then
/// - a real id: the phone's Google account picker (google_sign_in), the server verifies the ID token;
/// - "dev" (the local dev server simulates Google): asks for an email and a name instead;
/// - none: Google sign-in is off on this server (GOOGLE_DISABLED).
/// Returns null when the person cancels.
class GoogleAuth {
  GoogleAuth(this.ref);

  final Ref ref;
  Future<void>? _init;

  Future<GoogleIdentity?> pick(BuildContext context) async {
    final clientId = await ref.read(apiProvider).googleConfig();
    if (clientId == null || clientId.isEmpty) throw const ApiError(status: 400, code: 'GOOGLE_DISABLED');
    if (clientId == 'dev') {
      if (!context.mounted) return null;
      return _devSheet(context);
    }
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

  Future<GoogleIdentity?> _devSheet(BuildContext context) => showModalBottomSheet<GoogleIdentity>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => const _DevGoogleSheet(),
  );
}

final googleAuthProvider = Provider<GoogleAuth>((ref) => GoogleAuth(ref));

/// Local dev server only: Google is simulated, any email works (the server accepts `dev:EMAIL|NAME`).
class _DevGoogleSheet extends ConsumerStatefulWidget {
  const _DevGoogleSheet();

  @override
  ConsumerState<_DevGoogleSheet> createState() => _DevGoogleSheetState();
}

class _DevGoogleSheetState extends ConsumerState<_DevGoogleSheet> {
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
    Navigator.pop(context, GoogleIdentity(idToken: 'dev:$email|$name', email: email, name: name.isEmpty ? null : name));
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(i18nProvider);
    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.t('auth.dev.continue'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(t.t('auth.dev.note'), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            TextField(
              controller: _email,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: t.t('auth.dev.email'), hintText: 'sara@gmail.com'),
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
            FilledButton(onPressed: _go, child: Text(t.t('auth.dev.continue'))),
          ],
        ),
      ),
    );
  }
}
