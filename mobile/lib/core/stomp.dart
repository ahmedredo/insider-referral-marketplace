/// The few STOMP 1.2 frames the app needs (the same minimal client as the website's). Plain Dart, so the smoke
/// scripts use it too.
library;

String stompFrame(String command, Map<String, String> headers, [String body = '']) =>
    '$command\n${headers.entries.map((e) => '${e.key}:${e.value}').join('\n')}\n\n$body\u0000';

typedef StompFrame = ({String command, Map<String, String> headers, String body});

StompFrame? parseStompFrame(String raw) {
  final text = raw.replaceFirst(RegExp(r'^[\r\n]+'), '');
  if (text.isEmpty) return null;
  final split = text.indexOf('\n\n');
  final head = split >= 0 ? text.substring(0, split) : text;
  final body = split >= 0 ? text.substring(split + 2) : '';
  final lines = head.split('\n');
  final headers = <String, String>{};
  for (final l in lines.skip(1)) {
    final i = l.indexOf(':');
    if (i > 0) headers[l.substring(0, i)] = l.substring(i + 1);
  }
  return (command: lines.first.trim(), headers: headers, body: body);
}
