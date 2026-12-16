import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/core/live_socket/live_socket_io.dart';
import 'package:insider_referral/core/realtime.dart';

/// A tiny STOMP server: answers CONNECT, then sends heart-beats only while [beating] is on.
class _FakeServer {
  late HttpServer http;
  final connects = <String>[];
  final sockets = <WebSocket>[];
  bool beating = true;
  Timer? _beat;

  Future<void> start() async {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.transform(WebSocketTransformer()).listen((ws) {
      sockets.add(ws);
      ws.listen((data) {
        final text = '$data';
        if (text.startsWith('CONNECT')) {
          connects.add(text);
          ws.add('CONNECTED\nversion:1.2\nheart-beat:10000,0\n\n\u0000');
        }
      });
    });
    _beat = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!beating) return;
      for (final ws in sockets) {
        if (ws.readyState == WebSocket.open) ws.add('\n');
      }
    });
  }

  String get url => 'ws://127.0.0.1:${http.port}/ws';

  Future<void> close() async {
    _beat?.cancel();
    await http.close(force: true);
  }
}

Future<void> _until(bool Function() ok, {Duration timeout = const Duration(seconds: 5)}) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late _FakeServer server;
  late Realtime rt;

  setUp(() async {
    server = _FakeServer();
    await server.start();
    rt = Realtime(
      token: (_) async => 'tok',
      connect: (_) async => IoLiveSocket(await WebSocket.connect(server.url)),
      staleAfter: const Duration(milliseconds: 400),
      checkEvery: const Duration(milliseconds: 50),
    );
  });

  tearDown(() async {
    rt.dispose();
    await server.close();
  });

  test('asks the server for heart-beats', () async {
    rt.start();
    await _until(() => rt.connected);
    expect(server.connects.single, contains('heart-beat:0,10000'));
  });

  test('a socket kept alive by heart-beats is not replaced', () async {
    rt.start();
    await _until(() => rt.connected);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(server.connects, hasLength(1));
    rt.checkNow(); // back in the app: the socket is alive, nothing to do
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(server.connects, hasLength(1));
  });

  test('a silent (dead) socket is replaced and screens are told to catch up', () async {
    var caughtUp = 0;
    rt.reconnected.listen((_) => caughtUp++);
    rt.start();
    await _until(() => rt.connected);
    server.beating = false; // the phone's network dropped the socket without closing it
    await _until(() => server.connects.length == 2);
    await _until(() => caughtUp == 1);
    expect(rt.connected, isTrue);
  });

  test('coming back to the app reconnects at once when the socket is gone', () async {
    rt.start();
    await _until(() => rt.connected);
    server.beating = false;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    server.beating = true;
    rt.checkNow();
    await _until(() => server.connects.length >= 2);
  });
}
