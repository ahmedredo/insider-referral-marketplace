import 'dart:async';
import 'dart:io';

import 'live_socket.dart';

Future<LiveSocket> connect(String url) async => IoLiveSocket(await WebSocket.connect(url));

/// A dart:io WebSocket (Android, iOS, tests).
class IoLiveSocket implements LiveSocket {
  IoLiveSocket(this._ws);

  final WebSocket _ws;

  @override
  void add(String data) => _ws.add(data);

  @override
  StreamSubscription<dynamic> listen(void Function(dynamic data) onData, {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _ws.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  Future<void> close() => _ws.close();
}
