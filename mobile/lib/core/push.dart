import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/router.dart';
import 'api/models.dart';
import 'auth/session.dart';
import 'preferences.dart';

/// Firebase project `prolink-fe85f` (Firebase console → Project settings). These are app identifiers, not
/// secrets: they ship inside every copy of the app.
class _FirebaseConfig {
  static const projectId = 'prolink-fe85f';
  static const senderId = '651834540645';

  static FirebaseOptions? get current {
    // the web app has no push yet: notifications arrive inside the app (bell + live updates)
    if (kIsWeb) return null;
    if (Platform.isAndroid) {
      return const FirebaseOptions(
        apiKey: 'AIzaSyCpmjNxuaA8h4IR4ggJfEoMS0qJL3wOE-w',
        appId: '1:651834540645:android:963549a2ce92a549a2bc8c',
        messagingSenderId: senderId,
        projectId: projectId,
      );
    }
    if (Platform.isIOS) {
      return const FirebaseOptions(
        apiKey: 'AIzaSyB8AockuQ2e6mj-2i1wWDQSD5Ng9KqOa2I',
        appId: '1:651834540645:ios:5da9c6047aae556aa2bc8c',
        messagingSenderId: senderId,
        projectId: projectId,
        iosBundleId: 'com.prolinkcareers.app',
      );
    }
    return null;
  }
}

/// Push notifications on phones (the server sends them through Firebase Cloud Messaging when
/// `PUSH_PROVIDER=fcm`). While the app is open, notifications already arrive live over the socket, so this only
/// registers the phone and opens the page a tapped notification links to.
class PushNotifications {
  PushNotifications(this._container);

  final ProviderContainer _container;
  bool _ready = false;
  Future<void> _last = Future.value();

  /// Started from main(); never in tests. Any failure (no Google Play services, no network, a build without
  /// push permission) leaves the app working without push.
  Future<void> start() async {
    final options = _FirebaseConfig.current;
    if (options == null) return;
    try {
      await Firebase.initializeApp(options: options);
      _ready = true;
    } catch (e) {
      debugPrint('Push off: $e');
      return;
    }
    final messaging = FirebaseMessaging.instance;
    // classic FCM tokens: the server sends with {"message": {"token": …}} (PushSender.java), not to installation ids
    // ignore: deprecated_member_use
    messaging.onTokenRefresh.listen((t) => unawaited(_register(t)));
    FirebaseMessaging.onMessageOpenedApp.listen(_open);
    _container.listen<(int, Role)?>(sessionKeyProvider, (prev, next) {
      if (next != null && prev?.$1 != next.$1) unawaited(_enable());
    }, fireImmediately: true);
    followLanguage();
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null) _open(initial);
    } catch (_) {}
  }

  /// After sign-in: ask for permission once (Android 13+ and iOS show the system prompt), then register.
  Future<void> _enable() async {
    if (!_ready) return;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _register(token);
    } catch (e) {
      debugPrint('Push registration failed: $e');
    }
  }

  /// Changing the language in Settings changes the language of this phone's notifications too.
  @visibleForTesting
  void followLanguage() => _container.listen(langProvider, (_, _) {
    final token = _container.read(pushTokenProvider);
    if (token != null) unawaited(_register(token));
  });

  /// One at a time, each with the language at that moment, so the server ends up with the latest one.
  Future<void> _register(String token) => _last = _last.then((_) => _send(token));

  Future<void> _send(String token) async {
    if (_container.read(meProvider) == null) return;
    try {
      await _container.read(apiProvider).registerDevice(
        token,
        Platform.isIOS ? DevicePlatform.ios : DevicePlatform.android,
        _container.read(langProvider).name,
      );
      _container.read(pushTokenProvider.notifier).state = token;
    } catch (e) {
      debugPrint('Push registration failed: $e');
    }
  }

  /// The server puts an app path in `data.link`, e.g. /requests/42/chat.
  void _open(RemoteMessage m) {
    final link = m.data['link'];
    if (link is! String || !link.startsWith('/')) return;
    // wait for the stored session, so the router doesn't send the link to the sign-in page
    void go() => _container.read(routerProvider).push(link);
    if (_container.read(sessionProvider) is SessionLoading) {
      late final ProviderSubscription<SessionState> sub;
      sub = _container.listen(sessionProvider, (_, s) {
        if (s is SessionLoading) return;
        sub.close();
        if (s is SignedIn) go();
      });
    } else if (_container.read(sessionProvider) is SignedIn) {
      go();
    }
  }
}
