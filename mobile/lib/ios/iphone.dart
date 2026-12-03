import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The iPhone branch's features live in lib/ios/ and talk to ios/Runner/IPhoneFeatures.swift through this
/// channel. The shared app (lib/app, lib/core, lib/features) only places the widgets from here; on Android they
/// render nothing and do nothing.
bool get isIPhone => !kIsWeb && Platform.isIOS;

class IPhone {
  IPhone([MethodChannel? channel]) : _channel = channel ?? const MethodChannel('insider/iphone');

  final MethodChannel _channel;

  /// "authorized", "revoked", "notFound", "transferred" or "unknown".
  Future<String> appleCredentialState(String userId) async {
    try {
      return await _channel.invokeMethod<String>('appleCredentialState', {'userId': userId}) ?? 'unknown';
    } on PlatformException {
      return 'unknown';
    } on MissingPluginException {
      return 'unknown';
    }
  }

  /// Opens the Mail app's inbox. False when there's no Mail app.
  Future<bool> openMail() => _bool('openMail');

  /// The iOS share sheet. True when the person shared it somewhere.
  Future<bool> share({required String text, String? url}) => _bool('share', {'text': text, 'url': ?url});

  /// The Home Screen quick action that launched the app (handed out once).
  Future<String?> takeLaunchQuickAction() async {
    try {
      return await _channel.invokeMethod<String>('takeLaunchQuickAction');
    } on MissingPluginException {
      return null;
    }
  }

  /// Calls from iOS: quick actions while running, Apple ID revoked.
  void listen({required void Function(String type) onQuickAction, required void Function() onAppleRevoked}) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'quickAction':
          if (call.arguments case final String type) onQuickAction(type);
        case 'appleCredentialRevoked':
          onAppleRevoked();
      }
    });
  }

  Future<bool> _bool(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

final iPhoneProvider = Provider<IPhone>((ref) => IPhone());
