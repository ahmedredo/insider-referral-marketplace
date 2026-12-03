import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/features/notifications/notifications_screen.dart';

import 'support/app_harness.dart';
import 'support/fakes.dart';

Map<String, Object?> notif(int id, String type, Map<String, Object?> payload, {bool read = false}) => {
  'id': id,
  'type': type,
  'payloadJson': '{${payload.entries.map((e) => '"${e.key}":"${e.value}"').join(',')}}',
  'readAt': read ? '2026-11-02T10:00:00Z' : null,
  'createdAt': '2026-11-01T10:00:00Z',
};

String top(dynamic c) => c.read(routerProvider).routerDelegate.currentConfiguration.last.matchedLocation as String;

void main() {
  test('texts: by type, with variants and status labels; unknown types fall back to the default', () {
    AppNotification n(String type, Map<String, Object?> p) => AppNotification.fromJson(notif(1, type, p));
    expect(notificationText(n('NEW_REQUEST', {'title': 'Backend'}), en), en.t('notif.NEW_REQUEST', {'title': 'Backend'}));
    expect(
      notificationText(n('ACCOUNT_APPROVED', {'variant': 'REFERRER'}), en),
      en.t('notif.ACCOUNT_APPROVED.REFERRER'),
    );
    expect(
      notificationText(n('REQUEST_STATUS_CHANGED', {'title': 'QA', 'to': 'ACCEPTED'}), en),
      en.t('notif.REQUEST_STATUS_CHANGED', {'title': 'QA', 'to': 'ACCEPTED', 'toLabel': en.t('status.ACCEPTED')}),
    );
    expect(notificationText(n('SOMETHING_NEW', {}), en), en.t('notif.default'));
    expect(notificationTarget(n('PAYMENT_DUE', {'link': '/requests/42/payment'})), '/requests/42', reason: 'payment is on the request page');
    expect(notificationTarget(n('NEW_CHAT_MESSAGE', {'link': '/requests/42/chat'})), '/requests/42/chat');
  });

  testWidgets('alerts tab: unread badge, tap marks read and opens the page, mark all read', (tester) async {
    var list = [
      notif(1, 'NEW_REQUEST', {'title': 'Backend 1', 'link': '/requests/1'}),
      notif(2, 'PAYMENT_DUE', {'title': 'Backend 2', 'amount': '300'}),
      notif(3, 'VERIFICATION_APPROVED', {}, read: true),
    ];
    final calls = <String>[];
    final adapter = FakeAdapter(
      withRefresh((o) async {
        final p = o.path.replaceFirst('/api/v1', '');
        calls.add('${o.method} $p');
        if (p == '/notifications') return (200, list);
        if (p == '/notifications/unread-count') return (200, {'count': list.where((n) => n['readAt'] == null).length});
        final read = RegExp(r'^/notifications/(\d+)/read$').firstMatch(p);
        if (read != null) {
          list = [for (final n in list) n['id'] == int.parse(read[1]!) ? {...n, 'readAt': '2026-11-03T10:00:00Z'} : n];
          return (204, null);
        }
        if (p == '/notifications/read-all') {
          list = [for (final n in list) {...n, 'readAt': '2026-11-03T10:00:00Z'}];
          return (204, null);
        }
        if (p == '/opportunities') return (200, {'content': [], 'totalElements': 0, 'totalPages': 0, 'number': 0, 'size': 20});
        return (404, {'code': 'NOT_FOUND', 'message': p});
      }),
    );
    final c = await pumpApp(tester, adapter: adapter, store: signedInStore());

    expect(find.descendant(of: find.byType(Badge), matching: find.text('2')), findsWidgets, reason: 'two unread');

    await tester.tap(find.text(en.t('nav.notifications')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('notif.NEW_REQUEST', {'title': 'Backend 1', 'link': '/requests/1'})), findsOneWidget);
    expect(find.text(en.t('notif.VERIFICATION_APPROVED')), findsOneWidget);

    await tester.tap(find.text(en.t('notif.NEW_REQUEST', {'title': 'Backend 1', 'link': '/requests/1'})));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /notifications/1/read'));
    expect(top(c), '/requests/1');

    c.read(routerProvider).pop();
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsWidgets, reason: 'one left');

    await tester.tap(find.byTooltip(en.t('notif.markAll')));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /notifications/read-all'));
    expect(find.byType(Badge), findsNothing);
    expect(find.byTooltip(en.t('notif.markAll')), findsNothing, reason: 'nothing left to mark');
  });
}
