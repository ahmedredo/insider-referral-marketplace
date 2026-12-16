import 'dart:async';

import 'live_socket_io.dart' if (dart.library.js_interop) 'live_socket_web.dart' as impl;

/// The WebSocket the live updates run on: dart:io on phones, the browser's WebSocket on the web.
abstract class LiveSocket {
  void add(String data);

  StreamSubscription<dynamic> listen(void Function(dynamic data) onData, {Function? onError, void Function()? onDone, bool? cancelOnError});

  Future<void> close();
}

/// Opens a socket to [url] (completes once it is open, throws when it can't connect).
Future<LiveSocket> connectLiveSocket(String url) => impl.connect(url);
