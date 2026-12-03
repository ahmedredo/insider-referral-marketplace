import AuthenticationServices
import Flutter
import UIKit

/// iPhone-only features for lib/ios/ (channel "insider/iphone"). The shared app never calls this directly.
///
/// From Dart:
///   appleCredentialState(userId) -> "authorized" | "revoked" | "notFound" | "transferred" | "unknown"
///   openMail -> Bool                (opens the Mail app's inbox)
///   share({text, url}) -> Bool      (the iOS share sheet)
///   takeLaunchQuickAction -> String? (the Home Screen quick action that launched the app, once)
/// To Dart:
///   quickAction(type)               (a Home Screen quick action while the app is running)
///   appleCredentialRevoked          (the person stopped using Sign in with Apple for this app)
final class IPhoneFeaturesPlugin: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  private let channel: FlutterMethodChannel
  private var launchQuickAction: String?

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(credentialRevoked),
      name: ASAuthorizationAppleIDProvider.credentialRevokedNotification, object: nil)
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "insider/iphone", binaryMessenger: registrar.messenger())
    let instance = IPhoneFeaturesPlugin(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addSceneDelegate(instance)
  }

  // MARK: Dart -> iOS

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "appleCredentialState":
      guard let userId = args?["userId"] as? String, !userId.isEmpty else {
        result("unknown")
        return
      }
      ASAuthorizationAppleIDProvider().getCredentialState(forUserID: userId) { state, _ in
        let answer: String
        switch state {
        case .authorized: answer = "authorized"
        case .revoked: answer = "revoked"
        case .notFound: answer = "notFound"
        case .transferred: answer = "transferred"
        @unknown default: answer = "unknown"
        }
        DispatchQueue.main.async { result(answer) }
      }
    case "openMail":
      guard let url = URL(string: "message://") else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
    case "share":
      var items: [Any] = []
      if let text = args?["text"] as? String, !text.isEmpty { items.append(text) }
      if let link = args?["url"] as? String, let url = URL(string: link) { items.append(url) }
      guard !items.isEmpty, let top = Self.topViewController() else {
        result(false)
        return
      }
      let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
      sheet.completionWithItemsHandler = { _, completed, _, _ in result(completed) }
      top.present(sheet, animated: true)
    case "takeLaunchQuickAction":
      result(launchQuickAction)
      launchQuickAction = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: iOS -> Dart

  @objc private func credentialRevoked() {
    DispatchQueue.main.async { self.channel.invokeMethod("appleCredentialRevoked", arguments: nil) }
  }

  /// Cold launch from a quick action: kept until Dart asks (the router isn't ready yet).
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    if let item = connectionOptions?.shortcutItem { launchQuickAction = item.type }
    return false
  }

  /// The app was already running.
  func windowScene(
    _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) -> Bool {
    channel.invokeMethod("quickAction", arguments: shortcutItem.type)
    completionHandler(true)
    return true
  }

  private static func topViewController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}
