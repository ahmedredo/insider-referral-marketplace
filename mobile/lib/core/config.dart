import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Build-time configuration. Override with `--dart-define=API_BASE=https://api.example.com`.
class AppConfig {
  AppConfig._();

  static const _apiBaseOverride = String.fromEnvironment('API_BASE');

  /// Backend origin, without a trailing slash. Defaults to the local dev backend on :8090
  /// (10.0.2.2 is the host machine as seen from the Android emulator). In a browser the app is served by the same
  /// site as the API (prolinkcareers.com/app), so it defaults to the page's own origin.
  static String get apiBase {
    final base = _apiBaseOverride.isNotEmpty
        ? _apiBaseOverride
        : kIsWeb
        ? Uri.base.origin
        : (Platform.isAndroid ? 'http://10.0.2.2:8090' : 'http://localhost:8090');
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  static String get wsUrl => wsUrlFor(apiBase);

  /// The website (privacy policy and terms pages). In production it shares the API's address; for local tests pass
  /// `--dart-define=WEBSITE_BASE=http://<LAN_IP>:4200`.
  static const _websiteOverride = String.fromEnvironment('WEBSITE_BASE');
  static String get websiteBase {
    final base = _websiteOverride.isNotEmpty ? _websiteOverride : apiBase;
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  /// iOS only: the iOS OAuth client id from Google Cloud Console (`--dart-define=GOOGLE_IOS_CLIENT_ID=...`).
  /// Its reversed form must also be set as GOOGLE_REVERSED_CLIENT_ID in ios/Flutter/Google.xcconfig (the sign-in
  /// callback URL). Empty = real Google sign-in is off on iOS (the dev server's simulated Google still works).
  static const googleIosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');

  /// Our company page on LinkedIn ("Follow us on LinkedIn" in Settings). Empty = the link is hidden.
  /// Override per build with `--dart-define=LINKEDIN_PAGE_URL=https://www.linkedin.com/company/…`.
  static const linkedinPageUrl = String.fromEnvironment('LINKEDIN_PAGE_URL', defaultValue: 'https://www.linkedin.com/company/prolink-eg/');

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
