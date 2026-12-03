import 'dart:io' show Platform;

/// Build-time configuration. Override with `--dart-define=API_BASE=https://api.example.com`.
class AppConfig {
  AppConfig._();

  static const _apiBaseOverride = String.fromEnvironment('API_BASE');

  /// Backend origin, without a trailing slash. Defaults to the local dev backend on :8090
  /// (10.0.2.2 is the host machine as seen from the Android emulator).
  static String get apiBase {
    final base = _apiBaseOverride.isNotEmpty ? _apiBaseOverride : (Platform.isAndroid ? 'http://10.0.2.2:8090' : 'http://localhost:8090');
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  static String get wsUrl => wsUrlFor(apiBase);

  /// Signed file URLs are absolute in production (S3); the dev server returns a path (/dev-files?key=…)
  /// on the API host, which the web app resolves against its own origin.
  static Uri resolveFileUrl(String url, [String? base]) => Uri.parse(base ?? apiBase).resolve(url);

  /// http(s)://host[:port][/prefix] -> ws(s)://host[:port][/prefix]/ws
  static String wsUrlFor(String apiBase) {
    final u = Uri.parse(apiBase);
    final prefix = u.path.endsWith('/') ? u.path.substring(0, u.path.length - 1) : u.path;
    return u.replace(scheme: u.scheme == 'https' ? 'wss' : 'ws', path: '$prefix/ws').toString();
  }
}
