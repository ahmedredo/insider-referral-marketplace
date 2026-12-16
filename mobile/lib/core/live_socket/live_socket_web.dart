import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'live_socket.dart';

Future<LiveSocket> connect(String url) {
  final ws = web.WebSocket(url);
  final opened = Completer<LiveSocket>();
  final socket = _WebLiveSocket(ws);
  ws.onopen = ((web.Event _) {
    if (!opened.isCompleted) opened.complete(socket);
  }).toJS;
  ws.onerror = ((web.Event _) {
    if (!opened.isCompleted) opened.completeError(StateError('WebSocket failed'));
    socket._events.addError(StateError('WebSocket error'));
  }).toJS;
  ws.onclose = ((web.CloseEvent _) {
    if (!opened.isCompleted) opened.completeError(StateError('WebSocket closed'));
    socket._events.close();
  }).toJS;
  ws.onmessage = ((web.MessageEvent e) {
    final data = e.data;
    socket._events.add(data.isA<JSString>() ? (data as JSString).toDart : '$data');
  }).toJS;
  return opened.future;
}

/// The browser's WebSocket (the web app).
class _WebLiveSocket implements LiveSocket {
  _WebLiveSocket(this._ws);

  final web.WebSocket _ws;
  final _events = StreamController<dynamic>();

  @override
  void add(String data) {
    if (_ws.readyState == web.WebSocket.OPEN) _ws.send(data.toJS);
  }

  @override
  StreamSubscription<dynamic> listen(void Function(dynamic data) onData, {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _events.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  Future<void> close() async {
    _ws.close();
    if (!_events.isClosed) await _events.close();
  }
}
