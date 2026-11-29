import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/models.dart';

/// Where the session survives app restarts. The refresh token lives only here (Keychain / Keystore);
/// the 15-minute access token is never persisted.
abstract interface class TokenStore {
  Future<String?> readRefreshToken();
  Future<void> writeRefreshToken(String token);
  Future<Me?> readUser();
  Future<void> writeUser(Me me);
  Future<VerificationStatus?> readReferrerStatus();
  Future<void> writeReferrerStatus(VerificationStatus? status);
  Future<void> clear();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
      : _s = storage ??
            const FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device));

  final FlutterSecureStorage _s;

  static const _refresh = 'refreshToken';
  static const _user = 'user';
  static const _refStatus = 'referrerStatus';

  @override
  Future<String?> readRefreshToken() => _s.read(key: _refresh);

  @override
  Future<void> writeRefreshToken(String token) => _s.write(key: _refresh, value: token);

  @override
  Future<Me?> readUser() async {
    final raw = await _s.read(key: _user);
    if (raw == null) return null;
    try {
      return Me.fromJson(jsonDecode(raw) as Json);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> writeUser(Me me) => _s.write(key: _user, value: jsonEncode(me.toJson()));

  @override
  Future<VerificationStatus?> readReferrerStatus() async {
    final raw = await _s.read(key: _refStatus);
    return VerificationStatus.values.where((v) => v.wire == raw).firstOrNull;
  }

  @override
  Future<void> writeReferrerStatus(VerificationStatus? status) =>
      status == null ? _s.delete(key: _refStatus) : _s.write(key: _refStatus, value: status.wire);

  @override
  Future<void> clear() async {
    await _s.delete(key: _refresh);
    await _s.delete(key: _user);
    await _s.delete(key: _refStatus);
  }
}

/// For tests.
class MemoryTokenStore implements TokenStore {
  String? refreshToken;
  Me? user;
  VerificationStatus? referrerStatus;

  @override
  Future<String?> readRefreshToken() async => refreshToken;

  @override
  Future<void> writeRefreshToken(String token) async => refreshToken = token;

  @override
  Future<Me?> readUser() async => user;

  @override
  Future<void> writeUser(Me me) async => user = me;

  @override
  Future<VerificationStatus?> readReferrerStatus() async => referrerStatus;

  @override
  Future<void> writeReferrerStatus(VerificationStatus? status) async => referrerStatus = status;

  @override
  Future<void> clear() async {
    refreshToken = null;
    user = null;
    referrerStatus = null;
  }
}
