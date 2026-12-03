import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api/models.dart';
import 'auth/session.dart';
import 'config.dart';
import 'stomp.dart';

export 'stomp.dart';

/// Live updates over the server's STOMP WebSocket (/ws), the same queues the website uses:
/// chat messages (new, edited, deleted), read receipts, "typing…" and notifications.
/// Connects while signed in and reconnects with backoff; after a reconnect [reconnected] fires so screens can
/// fetch what they missed. Screens also refresh on their own now and then, so nothing depends on it.
class Realtime {
  Realtime({required Future<String?> Function(bool fresh) token, Future<WebSocket> Function(String url)? connect, bool enabled = true})
    : _token = token,
      _connect = connect ?? WebSocket.connect,
      _enabled = enabled;

  final Future<String?> Function(bool fresh) _token;
  final Future<WebSocket> Function(String url) _connect;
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

  WebSocket? _ws;
  StreamSubscription<dynamic>? _sub;
  Timer? _timer;
  bool _wanted = false, _connected = false, _everConnected = false, _disposed = false;
  int _retry = 0;

  bool get connected => _connected;

  void start() {
    if (_wanted || !_enabled || _disposed) return;
    _wanted = true;
    _open();
  }

  void stop() {
    _wanted = false;
    _connected = false;
    _everConnected = false;
    _retry = 0;
    _timer?.cancel();
    _sub?.cancel();
    _ws?.close();
    _ws = null;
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
    try {
      // the first connect uses the current token; reconnects get a fresh one (the old one may have expired)
      final token = await _token(_everConnected || _retry > 0);
      if (token == null || !_wanted) return;
      final ws = await _connect(AppConfig.wsUrl);
      if (!_wanted) {
        await ws.close();
        return;
      }
      _ws = ws;
      _sub = ws.listen((data) => _onData(ws, '$data'), onDone: () => _onClose(ws), onError: (_) => _onClose(ws), cancelOnError: true);
      ws.add(stompFrame('CONNECT', {'accept-version': '1.2', 'host': Uri.parse(AppConfig.wsUrl).host, 'heart-beat': '0,0', 'Authorization': 'Bearer $token'}));
    } catch (_) {
      _scheduleRetry();
    }
  }

  void _onData(WebSocket ws, String data) {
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

  void _onClose(WebSocket ws) {
    if (!identical(_ws, ws)) return;
    _connected = false;
    _ws = null;
    _scheduleRetry();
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
  ref.listen(meProvider.select((m) => m?.id), (_, id) {
    rt.stop();
    if (id != null) rt.start();
  }, fireImmediately: true);
  ref.onDispose(rt.dispose);
  return rt;
});
