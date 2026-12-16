import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api.dart';
import 'google_auth.dart' show SignInIdentity, SignInProvider;
import '../api/api_error.dart';
import '../api/auth_interceptor.dart';
import '../api/models.dart';
import '../config.dart';
import 'token_store.dart';

sealed class SessionState {
  const SessionState();
}

/// App start, before the stored session has been read.
class SessionLoading extends SessionState {
  const SessionLoading();
}

class SignedOut extends SessionState {
  const SignedOut();
}

class SignedIn extends SessionState {
  const SignedIn(this.me, {this.referrerStatus});

  final Me me;

  /// Referrers only; null while unknown (e.g. offline right after start).
  final VerificationStatus? referrerStatus;

  Role get role => me.role;

  SignedIn copyWith({Me? me, VerificationStatus? referrerStatus}) =>
      SignedIn(me ?? this.me, referrerStatus: referrerStatus ?? this.referrerStatus);
}

/// Web: stands for the refresh token, which only the browser's HttpOnly cookie holds.
const webRefreshCookie = 'web-cookie';

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

/// Swapped for a fake in tests.
final httpAdapterProvider = Provider<HttpClientAdapter?>((ref) => null);

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: AppConfig.apiBase,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      // phones: the backend returns the refresh token in the body (kept in the Keychain / Keystore). Browsers don't
      // say so: there it stays in an HttpOnly cookie that page scripts can't read, like the website.
      headers: {if (!kIsWeb) 'X-Client': 'mobile'},
    ),
  );
  final adapter = ref.watch(httpAdapterProvider);
  if (adapter != null) dio.httpClientAdapter = adapter;
  dio.interceptors.add(AuthInterceptor(dio, _LazyHooks(() => ref.read(sessionProvider.notifier))));
  return dio;
});

final apiProvider = Provider<Api>((ref) => Api(ref.watch(dioProvider)));

/// This phone's push token while it is registered with the server (see push.dart); signing out removes it there.
final pushTokenProvider = StateProvider<String?>((ref) => null);

final sessionProvider = NotifierProvider<SessionController, SessionState>(SessionController.new);

/// Signed-in user, or null.
final meProvider = Provider<Me?>(
  (ref) => switch (ref.watch(sessionProvider)) {
    SignedIn(:final me) => me,
    _ => null,
  },
);

/// Who is asking: account + the role it acts as. Data that depends on the user watches this, so it
/// reloads after a sign-in as someone else or a switch between job seeker and referrer.
final sessionKeyProvider = Provider<(int, Role)?>((ref) {
  final me = ref.watch(meProvider);
  return me == null ? null : (me.id, me.role);
});

/// Owns the tokens. Access token in memory only; refresh token in [TokenStore].
class SessionController extends Notifier<SessionState> implements TokenHooks {
  String? _access;
  String? _refresh;
  Future<String>? _refreshing;

  TokenStore get _store => ref.read(tokenStoreProvider);
  Api get _api => ref.read(apiProvider);

  @override
  SessionState build() => const SessionLoading();

  @override
  String? get accessToken => _access;

  @override
  bool get hasSession => _refresh != null;

  /// App start: show the cached user straight away (works offline), then refresh in the background.
  Future<void> restore() async {
    final refresh = await _store.readRefreshToken();
    final me = await _store.readUser();
    if (refresh == null || me == null) {
      await _store.clear();
      state = const SignedOut();
      return;
    }
    _refresh = refresh;
    state = SignedIn(me, referrerStatus: await _store.readReferrerStatus());
    unawaited(_revalidate());
  }

  Future<void> _revalidate() async {
    try {
      await refreshAccessToken();
      await reloadReferrerStatus();
    } catch (_) {
      // offline or server down: keep the cached session; a rejected refresh already signed us out
    }
  }

  /// The session continues in the role the user used last.
  Future<void> login(String username, String password) => _signIn(_api.login(username, password));

  Future<void> register(RegisterRequest body) => _signIn(_api.register(body));

  /// Sign in with Google; with [signUp] it also finishes a new account. Throws GOOGLE_SIGNUP_REQUIRED for a new
  /// Google account sent without details.
  Future<void> google(String idToken, {GoogleSignUp? signUp}) => _signIn(_api.googleSignIn(idToken, signUp: signUp));

  /// Sign in with Apple; the same as [google] (APPLE_SIGNUP_REQUIRED for a new account sent without details).
  Future<void> apple(String identityToken, {GoogleSignUp? signUp}) =>
      _signIn(_api.appleSignIn(identityToken, signUp: signUp));

  /// Google or Apple, whichever [id] came from.
  Future<void> social(SignInIdentity id, {GoogleSignUp? signUp}) => switch (id.provider) {
    SignInProvider.google => google(id.idToken, signUp: signUp),
    SignInProvider.apple => apple(id.idToken, signUp: signUp),
  };

  /// Deletes the account on the server, then forgets everything here. Throws (and stays signed in) when the server
  /// refuses, e.g. ACTIVE_REFERRALS.
  Future<void> deleteAccount({String? appleAuthorizationCode}) async {
    await _api.deleteAccount(appleAuthorizationCode: appleAuthorizationCode);
    await signOut(callServer: false);
  }

  /// Act as [role] (adds it on first use). The server returns new tokens for that role.
  Future<void> switchRole(Role role) => _signIn(_api.switchRole(role));

  Future<void> _signIn(Future<TokenResponse> call) async {
    final t = await call;
    await _keep(t);
    VerificationStatus? status;
    // one app for both sides: anyone who refers has a company status, whatever role the token defaults to
    if (t.user.holds(Role.referrer)) {
      try {
        status = await _fetchReferrerStatus();
      } on ApiError {
        // unknown for now; the router doesn't gate on an unknown status and it's reloaded later
      }
    } else {
      await _store.writeReferrerStatus(null);
    }
    state = SignedIn(t.user, referrerStatus: status);
  }

  @override
  Future<String> refreshAccessToken() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<String> _doRefresh() async {
    final rt = _refresh;
    if (rt == null) throw const ApiError(status: 401, code: 'INVALID_REFRESH_TOKEN');
    // web: an empty body makes the server use the HttpOnly cookie
    final t = await _api.refresh(rt == webRefreshCookie ? '' : rt);
    await _keep(t);
    if (state case final SignedIn s) state = s.copyWith(me: t.user);
    return t.accessToken;
  }

  /// Persist the rotated refresh token before anything else uses it.
  Future<void> _keep(TokenResponse t) async {
    // in a browser the token never reaches the app (HttpOnly cookie): remember only that there is one
    final rt = t.refreshToken ?? (kIsWeb ? webRefreshCookie : null);
    if (rt == null) throw const ApiError(code: 'NO_REFRESH_TOKEN', message: 'Server did not return a refresh token');
    await _store.writeRefreshToken(rt);
    await _store.writeUser(t.user);
    _refresh = rt;
    _access = t.accessToken;
  }

  @override
  void onRefreshRejected() => unawaited(signOut(callServer: false));

  /// Logs out on the server (all sessions) when [callServer], then forgets everything locally.
  Future<void> signOut({bool callServer = true}) async {
    final pushToken = ref.read(pushTokenProvider);
    if (pushToken != null) {
      ref.read(pushTokenProvider.notifier).state = null;
      // this phone stops getting the account's notifications (the server also drops it when someone else signs in)
      if (callServer && _access != null) {
        try {
          await _api.unregisterDevice(pushToken);
        } catch (_) {}
      }
    }
    if (callServer && _access != null) {
      try {
        await _api.logout();
      } catch (_) {
        // offline: the local sign-out still happens
      }
    }
    _access = null;
    _refresh = null;
    await _store.clear();
    state = const SignedOut();
  }

  /// After any call that returns a fresh Me.
  Future<void> updateMe(Me me) async {
    await _store.writeUser(me);
    if (state case final SignedIn s) state = s.copyWith(me: me);
  }

  /// Fetch the account again (review status, sign-up steps) and keep it. Errors are left to the caller.
  Future<Me?> reloadMe() async {
    if (state is! SignedIn) return null;
    final me = await _api.me();
    await updateMe(me);
    return me;
  }

  Future<void> reloadReferrerStatus() async {
    final s = state;
    if (s is! SignedIn || !s.me.holds(Role.referrer)) return;
    final status = await _fetchReferrerStatus();
    if (state case final SignedIn cur) state = cur.copyWith(referrerStatus: status);
  }

  Future<VerificationStatus?> _fetchReferrerStatus() async {
    final status = (await _api.getReferrerProfile()).verificationStatus;
    await _store.writeReferrerStatus(status);
    return status;
  }
}

class _LazyHooks implements TokenHooks {
  _LazyHooks(this._get);

  final TokenHooks Function() _get;

  @override
  String? get accessToken => _get().accessToken;

  @override
  bool get hasSession => _get().hasSession;

  @override
  Future<String> refreshAccessToken() => _get().refreshAccessToken();

  @override
  void onRefreshRejected() => _get().onRefreshRejected();
}
