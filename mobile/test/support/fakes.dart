import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/auth/session.dart';
import 'package:insider_referral/core/auth/token_store.dart';

typedef Handler = Future<(int, Object?)> Function(RequestOptions o);

/// Answers Dio requests in-process, so the real interceptors run.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  Handler handler;
  final calls = <RequestOptions>[];

  int count(String pathEnd) => calls.where((c) => c.path.endsWith(pathEnd)).length;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls.add(o);
    final (status, data) = await handler(o);
    return ResponseBody.fromString(
      data == null ? '' : jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> meJson({String role = 'CANDIDATE', bool phoneVerified = true}) => {
      'id': 1,
      'role': role,
      'email': 'a@b.test',
      'phoneVerified': phoneVerified,
      'locale': 'ar',
    };

Me meFrom({String role = 'CANDIDATE', bool phoneVerified = true}) => Me.fromJson(meJson(role: role, phoneVerified: phoneVerified));

/// Answers token refreshes (any refresh token is accepted) and delegates the rest.
Handler withRefresh(Handler rest, {String role = 'CANDIDATE', bool phoneVerified = true}) => (o) async {
      if (o.path.endsWith('/auth/refresh')) {
        return (200, {...tokens('a-new', 'r-new', role: role), 'user': meJson(role: role, phoneVerified: phoneVerified)});
      }
      return rest(o);
    };

Map<String, Object?> tokens(String access, String refresh, {String role = 'CANDIDATE'}) => {
      'accessToken': access,
      'refreshToken': refresh,
      'expiresIn': 900,
      'user': meJson(role: role),
    };

ProviderContainer container(FakeAdapter adapter, MemoryTokenStore store) {
  final c = ProviderContainer(overrides: [
    httpAdapterProvider.overrideWithValue(adapter),
    tokenStoreProvider.overrideWithValue(store),
  ]);
  return c;
}

/// Lets fire-and-forget futures (sign-out after a rejected refresh) finish.
Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
