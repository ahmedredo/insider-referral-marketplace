import 'package:dio/dio.dart';

/// A failed API call, normalised from the backend's `{code, message, fields?}` body.
class ApiError implements Exception {
  const ApiError({this.status, this.code, this.message, this.fields = const {}, this.network = false});

  /// HTTP status, or null when the server was never reached.
  final int? status;

  /// Stable backend code, e.g. `ACTIVE_REQUEST_EXISTS`. Clients translate `err.<code>`.
  final String? code;
  final String? message;

  /// Field name -> message, for validation errors (shown under the matching input).
  final Map<String, String> fields;

  /// No response at all: offline, DNS failure, timeout.
  final bool network;

  bool get isUnauthorized => status == 401;

  factory ApiError.fromDio(DioException e) {
    final r = e.response;
    if (r == null) return const ApiError(network: true);
    final data = r.data;
    if (data is Map) {
      final f = data['fields'];
      return ApiError(
        status: r.statusCode,
        code: data['code'] as String?,
        message: data['message'] as String?,
        fields: f is Map ? f.map((k, v) => MapEntry('$k', '$v')) : const {},
      );
    }
    return ApiError(status: r.statusCode);
  }

  /// Whatever was thrown -> ApiError (anything unexpected becomes a generic error).
  static ApiError of(Object error) {
    if (error is ApiError) return error;
    if (error is DioException) {
      return error.error is ApiError ? error.error as ApiError : ApiError.fromDio(error);
    }
    return const ApiError();
  }

  @override
  String toString() => 'ApiError(status: $status, code: $code)';
}
