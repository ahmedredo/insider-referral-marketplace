import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/core/api/api_error.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/auth/session.dart';
import 'package:insider_referral/core/auth/token_store.dart';

import 'support/fakes.dart';

void main() {
  late MemoryTokenStore store;

  setUp(() {
    store = MemoryTokenStore()
      ..refreshToken = 'r1'
      ..user = Me.fromJson(meJson());
  });

  test('parallel 401s share one refresh, rotated tokens are never reused', () async {
    final sentRefreshTokens = <String>[];
    var valid = 'a2';
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/refresh')) {
        final rt = (o.data as Map)['refreshToken'] as String;
        sentRefreshTokens.add(rt);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return switch (rt) {
          'r1' => (200, tokens('a2', 'r2')),
          'r2' => (200, tokens('a3', 'r3')),
          _ => (401, {'code': 'INVALID_REFRESH_TOKEN', 'message': 'reused'}),
        };
      }
      if (o.path.endsWith('/me')) {
        return o.headers['Authorization'] == 'Bearer $valid' ? (200, meJson()) : (401, {'code': 'UNAUTHORIZED', 'message': ''});
      }
      return (404, null);
    });
    final c = container(adapter, store);
    final session = c.read(sessionProvider.notifier);
    final api = c.read(apiProvider);

    // app start: background revalidation + three screens loading at once -> one refresh
    await session.restore();
    await Future.wait([api.me(), api.me(), api.me()]);
    expect(adapter.count('/auth/refresh'), 1);
    expect(store.refreshToken, 'r2');

    // the access token expires: three parallel 401s -> still one refresh, then each request retried once
    valid = 'a3';
    final results = await Future.wait([api.me(), api.me(), api.me()]);
    expect(results, hasLength(3));
    expect(adapter.count('/auth/refresh'), 2);
    expect(sentRefreshTokens, ['r1', 'r2']);
    expect(store.refreshToken, 'r3');
    expect(session.accessToken, 'a3');
    expect(c.read(sessionProvider), isA<SignedIn>());
  });

  test('a rejected refresh signs out and forgets the stored session', () async {
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/refresh')) return (401, {'code': 'INVALID_REFRESH_TOKEN', 'message': 'revoked'});
      return (401, {'code': 'UNAUTHORIZED', 'message': ''});
    });
    final c = container(adapter, store);
    await c.read(sessionProvider.notifier).restore();

    await expectLater(c.read(apiProvider).me(), throwsA(isA<ApiError>()));
    await settle();

    expect(c.read(sessionProvider), isA<SignedOut>());
    expect(store.refreshToken, isNull);
    expect(store.user, isNull);
    expect(adapter.count('/auth/logout'), 0);
  });

  test('a refresh that cannot reach the server keeps the session (offline)', () async {
    final adapter = FakeAdapter((o) async {
      throw DioException.connectionError(requestOptions: o, reason: 'offline');
    });
    final c = container(adapter, store);
    await c.read(sessionProvider.notifier).restore();

    final error = await c.read(apiProvider).me().then<ApiError?>((_) => null, onError: (Object e) => e as ApiError);
    await settle();

    expect(error?.network, isTrue);
    expect(c.read(sessionProvider), isA<SignedIn>());
    expect(store.refreshToken, 'r1');
  });

  test('login sends X-Client: mobile and keeps only the refresh token on disk', () async {
    store = MemoryTokenStore();
    final adapter = FakeAdapter((o) async {
      if (o.path.endsWith('/auth/login')) {
        expect(o.headers['X-Client'], 'mobile');
        return (200, tokens('a1', 'r1', role: 'REFERRER'));
      }
      if (o.path.endsWith('/referrer/profile')) {
        expect(o.headers['Authorization'], 'Bearer a1');
        return (
          200,
          {'userId': 1, 'fullName': 'X', 'verificationStatus': 'PENDING_VERIFICATION', 'displayMode': 'ANONYMOUS', 'payoutMode': 'DIRECT'},
        );
      }
      return (404, null);
    });
    final c = container(adapter, store);
    await c.read(sessionProvider.notifier).login('a@b.test', 'secret123');

    final s = c.read(sessionProvider) as SignedIn;
    expect(s.role, Role.referrer);
    expect(s.referrerStatus, VerificationStatus.pendingVerification);
    expect(store.refreshToken, 'r1');
    expect(store.referrerStatus, VerificationStatus.pendingVerification);
  });

  test('restore without a stored session ends signed out', () async {
    final c = container(FakeAdapter((o) async => (500, null)), MemoryTokenStore());
    await c.read(sessionProvider.notifier).restore();
    expect(c.read(sessionProvider), isA<SignedOut>());
  });

  test('backend errors are mapped to code, message and field errors', () async {
    final adapter = FakeAdapter(
      (o) async => (
        400,
        {
          'code': 'VALIDATION_FAILED',
          'message': 'Invalid',
          'fields': {'phone': 'must be an Egyptian mobile number'},
        },
      ),
    );
    final c = container(adapter, MemoryTokenStore());
    final e = await c.read(apiProvider).login('x', 'y').then<ApiError?>((_) => null, onError: (Object e) => e as ApiError);
    expect(e?.status, 400);
    expect(e?.code, 'VALIDATION_FAILED');
    expect(e?.fields['phone'], 'must be an Egyptian mobile number');
  });
}
