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

/// The signed-in user as the API returns it. [roles] defaults to just [role].
Map<String, Object?> meJson({String role = 'CANDIDATE', List<String>? roles}) => {
  'id': 1,
  'role': role,
  'roles': roles ?? [role],
  'email': 'sara@test.dev',
  'locale': 'en',
  'approvalStatus': 'APPROVED',
  'emailVerified': true,
  'hasPassword': true,
  'linkedinUrl': 'https://www.linkedin.com/in/sara-test',
  'linkedinStatus': 'VERIFIED',
};

Me meFrom({String role = 'CANDIDATE', List<String>? roles}) => Me.fromJson(meJson(role: role, roles: roles));

/// A small job taxonomy, like GET /taxonomy.
const taxonomyJson = {
  'fields': [
    {
      'code': 'software-and-it',
      'name': 'Software & IT',
      'specializations': [
        {'code': 'backend-development', 'name': 'Backend Development'},
        {'code': 'qa-and-testing', 'name': 'QA & Testing'},
      ],
    },
    {
      'code': 'data-and-ai',
      'name': 'Data & AI',
      'specializations': [
        {'code': 'data-engineering', 'name': 'Data Engineering'},
      ],
    },
  ],
  'industries': [
    {'code': 'telecommunications', 'name': 'Telecommunications'},
    {'code': 'banking', 'name': 'Banking'},
  ],
  'seniorities': ['INTERN', 'JUNIOR', 'MID', 'SENIOR', 'LEAD', 'MANAGER', 'DIRECTOR', 'EXECUTIVE'],
};

/// Answers token refreshes (any refresh token is accepted) and the taxonomy, and delegates the rest.
Handler withRefresh(Handler rest, {String role = 'CANDIDATE', List<String>? roles}) => (o) async {
  if (o.path.endsWith('/auth/refresh')) {
    return (200, {...tokens('a-new', 'r-new', role: role, roles: roles)});
  }
  if (o.path.endsWith('/taxonomy')) return (200, taxonomyJson);
  return rest(o);
};

Map<String, Object?> tokens(String access, String refresh, {String role = 'CANDIDATE', List<String>? roles}) => {
  'accessToken': access,
  'refreshToken': refresh,
  'expiresIn': 900,
  'user': meJson(role: role, roles: roles),
};

ProviderContainer container(FakeAdapter adapter, MemoryTokenStore store) {
  final c = ProviderContainer(overrides: [httpAdapterProvider.overrideWithValue(adapter), tokenStoreProvider.overrideWithValue(store)]);
  return c;
}

/// Lets fire-and-forget futures (sign-out after a rejected refresh) finish.
Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
