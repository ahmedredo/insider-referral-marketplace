import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'iphone.dart';

/// Apple's advice for Sign in with Apple: check on launch that the Apple ID still allows this app, and sign out when
/// the person stopped using Apple sign-in for it (Settings → Apple ID → Sign in with Apple) or signed out of the
/// Apple ID on this iPhone.
///
/// The Apple user id comes from Apple's sheet ([rememberFromSheet], memory) and is kept in the Keychain only once
/// that sign-in really signed someone in ([keep]). Simulated Apple (test servers) has none: nothing is checked.
class AppleIdWatch {
  AppleIdWatch(this._iphone, [FlutterSecureStorage? storage])
    : _store =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
          );

  static const _key = 'apple_user_id';
  final IPhone _iphone;
  final FlutterSecureStorage _store;
  String? _fromSheet;

  /// Apple's sheet just answered for this Apple user (not signed in to our server yet).
  void rememberFromSheet(String? appleUserId) => _fromSheet = appleUserId;

  /// Signed in to our server: keep the user id from the sheet, if the sign-in came from Apple.
  Future<void> keep() async {
    final id = _fromSheet;
    _fromSheet = null;
    if (id != null && id.isNotEmpty) await _store.write(key: _key, value: id);
  }

  Future<void> forget() async {
    _fromSheet = null;
    await _store.delete(key: _key);
  }

  /// False when Apple says this Apple ID no longer signs in to the app.
  Future<bool> stillAllowed() async {
    final id = await _store.read(key: _key);
    if (id == null) return true;
    final state = await _iphone.appleCredentialState(id);
    return state != 'revoked' && state != 'notFound';
  }
}

final appleIdWatchProvider = Provider<AppleIdWatch>((ref) => AppleIdWatch(ref.read(iPhoneProvider)));
