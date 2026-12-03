import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ios/apple_id_watch.dart';
import '../api/api_error.dart';
import 'google_auth.dart';
import 'session.dart';

/// How the server offers Sign in with Apple.
class AppleConfig {
  const AppleConfig({required this.simulated});

  /// A test server without Apple keys: the app asks for an email instead of opening Apple's sheet.
  final bool simulated;
}

/// Sign in with Apple, on iPhone only (App Store rule 4.8: an app with Google sign-in offers Apple too), when the
/// server has it on. Null hides the button. Unknown (offline) counts as off.
final appleConfigProvider = FutureProvider<AppleConfig?>((ref) async {
  if (kIsWeb || !Platform.isIOS) return null;
  try {
    final c = await ref.read(apiProvider).appleConfig();
    return c.enabled ? AppleConfig(simulated: c.simulated) : null;
  } catch (_) {
    return null;
  }
});

/// What Apple's sheet answers (ios/Runner/AppDelegate.swift, channel "insider/apple_sign_in").
class AppleCredential {
  const AppleCredential({required this.identityToken, this.authorizationCode, this.email, this.fullName});

  final String identityToken;
  final String? authorizationCode, email, fullName;
}

/// "Sign in with Apple": Apple's own sheet (Face ID / Apple ID password); the server verifies the identity token.
class AppleAuth {
  AppleAuth(this.ref);

  final Ref ref;
  static const _channel = MethodChannel('insider/apple_sign_in');

  /// Null when the person cancels.
  Future<SignInIdentity?> pick(BuildContext context) async {
    final config = await ref.read(appleConfigProvider.future);
    if (config == null) throw const ApiError(status: 400, code: 'APPLE_DISABLED');
    if (config.simulated) {
      if (!context.mounted) return null;
      return showDevSignInSheet(context, SignInProvider.apple);
    }
    final c = await _signIn();
    if (c == null) return null;
    return SignInIdentity(
      idToken: c.identityToken,
      email: c.email ?? '',
      name: c.fullName,
      provider: SignInProvider.apple,
    );
  }

  /// A fresh one-time code from Apple, sent with the account deletion so the server can revoke the Apple tokens.
  /// Null on a simulated server, or when the person cancels (the deletion still goes ahead).
  Future<String?> authorizationCodeForDeletion() async {
    final config = await ref.read(appleConfigProvider.future);
    if (config == null || config.simulated) return null;
    try {
      return (await _signIn())?.authorizationCode;
    } on ApiError {
      return null;
    }
  }

  Future<AppleCredential?> _signIn() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('signIn');
      final token = m?['identityToken'] as String?;
      if (token == null) throw const ApiError(status: 401, code: 'APPLE_TOKEN_INVALID');
      // iPhone branch: kept once the sign-in succeeds, to check later that the Apple ID still allows the app
      ref.read(appleIdWatchProvider).rememberFromSheet(m?['user'] as String?);
      return AppleCredential(
        identityToken: token,
        authorizationCode: m?['authorizationCode'] as String?,
        email: m?['email'] as String?,
        fullName: m?['fullName'] as String?,
      );
    } on PlatformException catch (e) {
      if (e.code == 'CANCELED') return null;
      throw const ApiError(status: 401, code: 'APPLE_TOKEN_INVALID');
    }
  }
}

final appleAuthProvider = Provider<AppleAuth>((ref) => AppleAuth(ref));
