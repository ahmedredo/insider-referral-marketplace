import AuthenticationServices
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleSignInPlugin") {
      AppleSignInPlugin.register(with: registrar)
    }
    // iPhone branch: quick actions, share sheet, Mail, Apple ID state (IPhoneFeatures.swift)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "IPhoneFeaturesPlugin") {
      IPhoneFeaturesPlugin.register(with: registrar)
    }
  }
}

/// Sign in with Apple through Apple's own sheet (AuthenticationServices), for lib/core/auth/apple_auth.dart.
/// "signIn" answers the identity token (verified by our server), a one-time authorization code (sent along when the
/// account is deleted, so the server can revoke the Apple tokens), and the name and email Apple shares the first
/// time only. Errors: CANCELED when the person closes the sheet, FAILED otherwise.
final class AppleSignInPlugin: NSObject, FlutterPlugin, ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding
{
  private var pending: FlutterResult?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "insider/apple_sign_in", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(AppleSignInPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "signIn":
      if pending != nil {
        result(FlutterError(code: "FAILED", message: "Sign in with Apple is already open", details: nil))
        return
      }
      pending = result
      let request = ASAuthorizationAppleIDProvider().createRequest()
      request.requestedScopes = [.fullName, .email]
      let controller = ASAuthorizationController(authorizationRequests: [request])
      controller.delegate = self
      controller.presentationContextProvider = self
      controller.performRequests()
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func authorizationController(
    controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
      let tokenData = credential.identityToken,
      let token = String(data: tokenData, encoding: .utf8)
    else {
      finish(FlutterError(code: "FAILED", message: "Apple returned no identity token", details: nil))
      return
    }
    var answer: [String: Any] = ["identityToken": token, "user": credential.user]
    if let codeData = credential.authorizationCode, let code = String(data: codeData, encoding: .utf8) {
      answer["authorizationCode"] = code
    }
    if let email = credential.email { answer["email"] = email }
    if let name = credential.fullName {
      let formatted = PersonNameComponentsFormatter.localizedString(from: name, style: .default)
        .trimmingCharacters(in: .whitespaces)
      if !formatted.isEmpty { answer["fullName"] = formatted }
    }
    finish(answer)
  }

  func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
    let canceled = (error as? ASAuthorizationError)?.code == .canceled
    finish(FlutterError(code: canceled ? "CANCELED" : "FAILED", message: error.localizedDescription, details: nil))
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    return windows.first { $0.isKeyWindow } ?? windows.first ?? ASPresentationAnchor()
  }

  private func finish(_ value: Any?) {
    let result = pending
    pending = nil
    result?(value)
  }
}
