import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api/models.dart';
import 'auth/session.dart';
import 'config.dart';
import 'live_socket/live_socket.dart';
import 'stomp.dart';

export 'stomp.dart';

/// Live updates over the server's STOMP WebSocket (/ws), the same queues the website uses:
/// chat messages (new, edited, deleted), read receipts, "typing…" and notifications.
/// Connects while signed in and reconnects with backoff; after a reconnect [reconnected] fires so screens can
/// fetch what they missed. Screens also refresh on their own now and then, so nothing depends on it.
///
/// Phones drop idle sockets without telling the app (screen off, app in the background, Wi-Fi / mobile data
/// switch). So the server sends a heart-beat every 10s, a socket that stays silent for [staleAfter] is replaced,
/// and coming back to the app ([checkNow]) reconnects at once instead of waiting for the backoff.
class Realtime {
  Realtime({
    required Future<String?> Function(bool fresh) token,
    Future<LiveSocket> Function(String url)? connect,
    bool enabled = true,
    this.staleAfter = const Duration(seconds: 25),
    this.checkEvery = const Duration(seconds: 5),
    DateTime Function()? now,
  }) : _token = token,
       _connect = connect ?? connectLiveSocket,
       _enabled = enabled,
       _now = now ?? DateTime.now;

  /// No frame (not even a heart-beat) for this long means the socket is dead: 2.5 missed beats.
  final Duration staleAfter;

  /// How often a connected socket is checked for silence.
  final Duration checkEvery;
  final DateTime Function() _now;

  final Future<String?> Function(bool fresh) _token;
  final Future<LiveSocket> Function(String url) _connect;
  final bool _enabled;

  final _chat = StreamController<ChatMessage>.broadcast();
  final _reads = StreamController<ReadReceipt>.broadcast();
  final _typing = StreamController<TypingSignal>.broadcast();
  final _notifications = StreamController<Json>.broadcast();
  final _reconnected = StreamController<void>.broadcast();
  final _readLocally = StreamController<int>.broadcast();

  /// New and changed (edited / deleted) chat messages.
  Stream<ChatMessage> get chat => _chat.stream;

  /// The other party read my messages up to an id.
  Stream<ReadReceipt> get reads => _reads.stream;

  /// The other party is typing.
  Stream<TypingSignal> get typing => _typing.stream;
  Stream<Json> get notifications => _notifications.stream;
  Stream<void> get reconnected => _reconnected.stream;

  /// I just read a chat here (the unread badges count again).
  Stream<int> get readLocally => _readLocally.stream;

  LiveSocket? _ws;
  StreamSubscription<dynamic>? _sub;
  Timer? _timer, _watchdog;
  DateTime _lastSeen = DateTime.fromMillisecondsSinceEpoch(0);
  bool _wanted = false, _connected = false, _everConnected = false, _disposed = false, _opening = false;
  int _retry = 0;

  bool get connected => _connected;

  void start() {
    if (_wanted || !_enabled || _disposed) return;
    _wanted = true;
    _open();
  }

  void stop() {
    _wanted = false;
    _everConnected = false;
    _retry = 0;
    _timer?.cancel();
    _drop();
  }

  /// The app came back to the foreground (or the network returned): a socket that died meanwhile is replaced
  /// right away. Nothing happens while the connection is alive or still being opened.
  void checkNow() {
    if (!_wanted || _disposed || _opening) return;
    if (_ws != null && !_connected) return; // still connecting
    if (_connected && _now().difference(_lastSeen) <= staleAfter) return; // alive
    _timer?.cancel();
    _drop();
    _open();
  }

  /// Forget the current socket without waiting for its close handshake (a dead socket may never answer).
  void _drop() {
    _watchdog?.cancel();
    _watchdog = null;
    _connected = false;
    _sub?.cancel();
    _sub = null;
    final ws = _ws;
    _ws = null;
    ws?.close().ignore();
  }

  void dispose() {
    stop();
    _disposed = true;
    for (final c in [_chat, _reads, _typing, _notifications, _reconnected, _readLocally]) {
      c.close();
    }
  }

  /// Tell the other party in this chat that I'm typing (best effort; nothing happens while offline).
  void sendTyping(int requestId) {
    if (_connected) _ws?.add(stompFrame('SEND', {'destination': '/app/chat/$requestId/typing', 'content-type': 'application/json'}, '{}'));
  }

  void markedReadLocally(int requestId) {
    if (!_disposed) _readLocally.add(requestId);
  }

  Future<void> _open() async {
    if (_opening || _ws != null) return;
    _opening = true;
    try {
      // the first connect uses the current token; reconnects get a fresh one (the old one may have expired)
      final token = await _token(_everConnected || _retry > 0);
      if (token == null || !_wanted) return;
      final ws = await _connect(AppConfig.wsUrl);
      if (!_wanted || _ws != null) {
        await ws.close();
        return;
      }
      _ws = ws;
      _lastSeen = _now();
      _sub = ws.listen((data) => _onData(ws, '$data'), onDone: () => _onClose(ws), onError: (_) => _onClose(ws), cancelOnError: true);
      // ask the server for a heart-beat every 10s (we send none: a backgrounded app can't keep a timer going)
      ws.add(stompFrame('CONNECT', {'accept-version': '1.2', 'host': Uri.parse(AppConfig.wsUrl).host, 'heart-beat': '0,10000', 'Authorization': 'Bearer $token'}));
    } catch (_) {
      _scheduleRetry();
    } finally {
      _opening = false;
    }
  }

  void _onData(LiveSocket ws, String data) {
    if (!identical(_ws, ws)) return;
    _lastSeen = _now();
    for (final raw in data.split('\u0000')) {
      final f = parseStompFrame(raw);
      if (f == null) continue;
      if (f.command == 'CONNECTED') {
        _retry = 0;
        for (final (id, dest) in const [
          ('chat', '/user/queue/chat'),
          ('notif', '/user/queue/notifications'),
          ('read', '/user/queue/chat-read'),
          ('typing', '/user/queue/chat-typing'),
        ]) {
          ws.add(stompFrame('SUBSCRIBE', {'id': id, 'destination': dest}));
        }
        _connected = true;
        _watchdog?.cancel();
        _watchdog = Timer.periodic(checkEvery, (_) => _checkAlive(ws));
        if (_everConnected) _reconnected.add(null);
        _everConnected = true;
      } else if (f.command == 'MESSAGE') {
        Object? body;
        try {
          body = jsonDecode(f.body);
        } catch (_) {
          continue;
        }
        if (body is! Map) continue;
        final j = body.cast<String, dynamic>();
        switch (f.headers['subscription']) {
          case 'chat':
            _chat.add(ChatMessage.fromJson(j));
          case 'notif':
            _notifications.add(j);
          case 'read':
            _reads.add(ReadReceipt.fromJson(j));
          case 'typing':
            _typing.add(TypingSignal.fromJson(j));
        }
      }
    }
  }

  void _onClose(LiveSocket ws) {
    if (!identical(_ws, ws)) return;
    _drop();
    _scheduleRetry();
  }

  /// Silent for too long: the socket is dead even though nobody closed it. Replace it.
  void _checkAlive(LiveSocket ws) {
    if (!identical(_ws, ws) || !_connected) return;
    if (_now().difference(_lastSeen) <= staleAfter) return;
    _drop();
    _open();
  }

  void _scheduleRetry() {
    if (!_wanted || _disposed) return;
    final delay = Duration(milliseconds: math.min(30000, 1000 * (1 << math.min(_retry++, 5))));
    _timer?.cancel();
    _timer = Timer(delay, _open);
  }

  @visibleForTesting
  void debugEmit({ChatMessage? chat, ReadReceipt? read, TypingSignal? typing, Json? notification, bool reconnected = false}) {
    if (chat != null) _chat.add(chat);
    if (read != null) _reads.add(read);
    if (typing != null) _typing.add(typing);
    if (notification != null) _notifications.add(notification);
    if (reconnected) _reconnected.add(null);
  }
}

/// False in tests (no sockets); the streams still work, so tests push events with [Realtime.debugEmit].
final realtimeEnabledProvider = Provider<bool>((ref) => true);

/// The one live connection, open while someone is signed in.
final realtimeProvider = Provider<Realtime>((ref) {
  final rt = Realtime(
    enabled: ref.watch(realtimeEnabledProvider),
    token: (fresh) async {
      final s = ref.read(sessionProvider.notifier);
      if (!fresh && s.accessToken != null) return s.accessToken;
      if (!s.hasSession) return null;
      try {
        return await s.refreshAccessToken();
      } catch (_) {
        return null;
      }
    },
  );
  // back in the app: reconnect at once if the phone dropped the socket while it was in the background
  if (rt._enabled) {
    final lifecycle = AppLifecycleListener(onResume: rt.checkNow);
    ref.onDispose(lifecycle.dispose);
  }
  ref.listen(meProvider.select((m) => m?.id), (_, id) {
    rt.stop();
    if (id != null) rt.start();
  }, fireImmediately: true);
  ref.onDispose(rt.dispose);
  return rt;
});
