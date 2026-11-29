import 'package:dio/dio.dart';

import 'api.dart' show noRefresh;
import 'api_error.dart';

/// What the interceptor needs from the session (implemented by SessionController).
abstract interface class TokenHooks {
  /// Current access token (memory only), or null.
  String? get accessToken;

  /// True while we hold a refresh token.
  bool get hasSession;

  /// One shared in-flight refresh: concurrent callers get the same future, so a rotated refresh
  /// token is never sent twice (reuse would revoke every session). Throws [ApiError].
  Future<String> refreshAccessToken();

  /// The server refused the refresh token: sign out locally.
  void onRefreshRejected();
}

/// Adds the bearer token; on 401 refreshes once (shared) and retries the request once.
/// Network failures during refresh keep the session (patchy mobile data); 401/403 sign out.
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._dio, this._hooks);

  final Dio _dio;
  final TokenHooks _hooks;

  static const _public = ['/api/v1/auth/login', '/api/v1/auth/register', '/api/v1/auth/refresh'];
  static const _retried = 'authRetried';

  static bool _isPublic(RequestOptions o) => _public.any(o.path.endsWith);

  /// The server refused the refresh token (vs. "couldn't reach it").
  static bool isRejection(ApiError e) => e.status == 401 || e.status == 403;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (_isPublic(options)) return handler.next(options);
    var token = _hooks.accessToken;
    // e.g. right after app start: get a token first instead of spending a round trip on a 401
    if (token == null && _hooks.hasSession && options.extra[noRefresh] != true) {
      try {
        token = await _hooks.refreshAccessToken();
      } catch (e) {
        final err = ApiError.of(e);
        if (isRejection(err)) _hooks.onRefreshRejected();
        return handler.reject(DioException(requestOptions: options, error: err, type: DioExceptionType.unknown));
      }
    }
    if (token != null) options.headers['Authorization'] = 'Bearer $token';
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final o = err.requestOptions;
    final skip = err.response?.statusCode != 401 ||
        _isPublic(o) ||
        o.extra[_retried] == true ||
        o.extra[noRefresh] == true ||
        !_hooks.hasSession;
    if (skip) return handler.next(err);

    final String token;
    try {
      final current = _hooks.accessToken;
      // another request already refreshed while this one was in flight: just retry with the new token
      token = current != null && o.headers['Authorization'] != 'Bearer $current' ? current : await _hooks.refreshAccessToken();
    } catch (e) {
      final apiErr = ApiError.of(e);
      if (isRejection(apiErr)) _hooks.onRefreshRejected();
      return handler.next(DioException(requestOptions: o, response: err.response, error: apiErr, type: err.type));
    }

    final data = o.data;
    final retry = o.copyWith(
      headers: {...o.headers, 'Authorization': 'Bearer $token'},
      extra: {...o.extra, _retried: true},
      data: data is FormData ? data.clone() : data,
    );
    try {
      handler.resolve(await _dio.fetch<dynamic>(retry));
    } on DioException catch (e) {
      handler.next(e);
    }
  }
}
