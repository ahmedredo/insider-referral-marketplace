import '../app/paths.dart';

/// Home Screen quick actions (long-press the app icon), declared in ios/Runner/Info.plist
/// (UIApplicationShortcutItems). Each opens a tab of the shared app.
abstract final class QuickActions {
  static const paths = {
    'jobs': Paths.opportunities,
    'requests': Paths.requests,
    'chats': Paths.chats,
    'alerts': Paths.notifications,
  };

  /// Where [type] goes; null for an unknown action. Signed-out people are sent to sign-in by the router as usual.
  static String? pathFor(String type) => paths[type];
}
