import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/auth/session.dart';
import 'package:insider_referral/core/i18n/i18n.dart';
import 'package:insider_referral/core/preferences.dart';
import 'package:insider_referral/core/push.dart';
import 'package:insider_referral/core/realtime.dart';
import 'package:insider_referral/features/notifications/notification_popup.dart';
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
    // a status change says what happened, picked by the new status (and where it came from)
    expect(notificationText(n('REQUEST_STATUS_CHANGED', {'to': 'ACCEPTED'}), en), en.t('notif.REQUEST_STATUS_CHANGED.ACCEPTED'));
    expect(notificationText(n('REQUEST_STATUS_CHANGED', {'from': 'REQUESTED', 'to': 'EXPIRED'}), en), "The referrer didn't answer in time.");
    expect(notificationText(n('REQUEST_STATUS_CHANGED', {'from': 'ACCEPTED', 'to': 'EXPIRED'}), en), "The CV wasn't referred in time.");
    expect(notificationText(n('REQUEST_STATUS_CHANGED', {'from': 'PAID', 'to': 'EXPIRED'}), en), 'Time ran out before the next step.');
    expect(notificationText(n('REQUEST_STATUS_CHANGED', {'to': 'SOMETHING_NEW'}), en), startsWith('Now: '));
    // which job and company it is about; "Request #5" when the job isn't known; nothing for other alerts
    final expired = n('REQUEST_STATUS_CHANGED', {'requestId': 5, 'to': 'EXPIRED', 'opportunityTitle': 'Backend Engineer', 'company': 'Vodafone'});
    expect(notificationSubject(expired, en), 'Backend Engineer · Vodafone');
    expect(expired.toStatus, RequestStatus.expired);
    expect(notificationSubject(n('PAYMENT_CONFIRMED', {'requestId': 5}), en), 'Request #5');
    expect(notificationSubject(n('VERIFICATION_APPROVED', {}), en), isNull);
    expect(n('PAYMENT_CONFIRMED', {'requestId': 5}).toStatus, isNull);
    expect(notificationText(n('SOMETHING_NEW', {}), en), en.t('notif.default'));
    expect(notificationTarget(n('PAYMENT_DUE', {'link': '/requests/42/payment'})), '/requests/42', reason: 'payment is on the request page');
    expect(notificationTarget(n('NEW_CHAT_MESSAGE', {'link': '/requests/42/chat'})), '/requests/42/chat');
    // chat: who wrote, by the side you're on; older alerts without it keep the count text
    expect(notificationText(n('NEW_CHAT_MESSAGE', {'variant': 'REFERRER', 'count': 2}), en), 'A job seeker wrote to you.');
    expect(notificationText(n('NEW_CHAT_MESSAGE', {'variant': 'SEEKER', 'count': 1}), en), 'Your referrer wrote to you.');
    expect(notificationText(n('NEW_CHAT_MESSAGE', {'count': 3}), en), 'New messages (3)');
    // our reply to a problem or suggestion opens "Your messages", also alerts sent before it carried the link
    expect(notificationTarget(n('FEEDBACK_REPLY', {'reply': 'Fixed'})), '/settings/messages');
    expect(n('FEEDBACK_REPLY', {'reply': 'Fixed'}).type, 'FEEDBACK_REPLY');
  });

  test('age: just now, minutes, hours, yesterday, days, then the date', () async {
    await initializeDateFormatting();
    final now = DateTime(2026, 12, 17, 12);
    expect(notificationAge(now.subtract(const Duration(seconds: 20)), en, now: now), 'Just now');
    expect(notificationAge(now.subtract(const Duration(minutes: 5)), en, now: now), '5 min ago');
    expect(notificationAge(now.subtract(const Duration(hours: 3)), en, now: now), '3 h ago');
    expect(notificationAge(now.subtract(const Duration(hours: 30)), en, now: now), 'Yesterday');
    expect(notificationAge(now.subtract(const Duration(days: 4)), en, now: now), '4 days ago');
    expect(notificationAge(DateTime(2026, 12, 1, 9), en, now: now), '1 Dec 2026');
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
    expect(calls, isNot(contains('POST /notifications/read-all')), reason: 'not seen while on another tab');

    // opening the tab is seeing them: all marked read at once, the badge clears, the new ones stay highlighted
    await tester.tap(find.text(en.t('m.nav.alerts')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('notif.NEW_REQUEST', {'title': 'Backend 1', 'link': '/requests/1'})), findsOneWidget);
    expect(find.text(en.t('notif.VERIFICATION_APPROVED')), findsOneWidget);
    expect(calls, contains('POST /notifications/read-all'));
    expect(find.byType(Badge), findsNothing, reason: 'nothing left unread');
    expect(
      find.byWidgetPredicate((w) => w is Semantics && w.properties.label == en.t('m.notif.new')),
      findsNWidgets(2),
      reason: 'still marked new for this visit',
    );
    expect(find.byTooltip(en.t('notif.markAll')), findsNothing, reason: 'no button needed');

    // tapping one just opens it
    await tester.tap(find.text(en.t('notif.NEW_REQUEST', {'title': 'Backend 1', 'link': '/requests/1'})));
    await tester.pumpAndSettle();
    expect(top(c), '/requests/1');
  });

  testWidgets('pop-up: a live notification slides in on other pages, tap opens it; not shown on the alerts tab', (tester) async {
    var list = <Map<String, Object?>>[];
    final calls = <String>[];
    final adapter = FakeAdapter(
      withRefresh((o) async {
        final p = o.path.replaceFirst('/api/v1', '');
        calls.add('${o.method} $p');
        if (p == '/notifications') return (200, list);
        if (p == '/notifications/unread-count') return (200, {'count': list.where((n) => n['readAt'] == null).length});
        if (RegExp(r'^/notifications/(\d+)/read$').hasMatch(p) || p == '/notifications/read-all') return (204, null);
        if (p == '/opportunities') return (200, {'content': [], 'totalElements': 0, 'totalPages': 0, 'number': 0, 'size': 20});
        return (404, {'code': 'NOT_FOUND', 'message': p});
      }),
    );
    final c = await pumpApp(tester, adapter: adapter, store: signedInStore());
    final rt = c.read(realtimeProvider);
    final text = en.t('notif.NEW_REQUEST', {'title': 'Backend 1'});

    rt.debugEmit(notification: {'id': 9, 'type': 'NEW_REQUEST', 'title': 'Backend 1', 'link': '/requests/1'});
    await tester.pumpAndSettle();
    expect(find.byType(NotificationBanner), findsOneWidget);
    expect(find.text(en.t('m.notif.kind.newRequest')), findsOneWidget);
    expect(find.text(text), findsOneWidget);

    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /notifications/9/read'));
    expect(top(c), '/requests/1');
    expect(find.byType(NotificationBanner), findsNothing);

    // already on the page it points to (opened on top of a tab, like a chat): no banner; another page's still shows
    rt.debugEmit(notification: {'id': 11, 'type': 'REQUEST_STATUS_CHANGED', 'to': 'ACCEPTED', 'requestId': '1', 'link': '/requests/1'});
    await tester.pumpAndSettle();
    expect(find.byType(NotificationBanner), findsNothing);
    rt.debugEmit(notification: {'id': 12, 'type': 'REQUEST_STATUS_CHANGED', 'to': 'ACCEPTED', 'requestId': '3', 'link': '/requests/3'});
    await tester.pumpAndSettle();
    expect(find.byType(NotificationBanner), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    // on the alerts tab the list already shows it
    c.read(routerProvider).go('/notifications');
    await tester.pumpAndSettle();
    rt.debugEmit(notification: {'id': 10, 'type': 'NEW_REQUEST', 'title': 'Backend 2', 'link': '/requests/2'});
    await tester.pumpAndSettle();
    expect(find.byType(NotificationBanner), findsNothing);
    await tester.pump(const Duration(seconds: 1)); // the list reload and read mark it triggers
    await tester.pumpAndSettle();
  });

  testWidgets('pop-up: goes away by itself after a few seconds', (tester) async {
    final adapter = FakeAdapter(
      withRefresh((o) async {
        final p = o.path.replaceFirst('/api/v1', '');
        if (p == '/notifications') return (200, <Object>[]);
        if (p == '/notifications/unread-count') return (200, {'count': 0});
        if (p == '/opportunities') return (200, {'content': [], 'totalElements': 0, 'totalPages': 0, 'number': 0, 'size': 20});
        return (404, {'code': 'NOT_FOUND', 'message': p});
      }),
    );
    final c = await pumpApp(tester, adapter: adapter, store: signedInStore());
    c.read(realtimeProvider).debugEmit(notification: {'id': 3, 'type': 'NEW_CHAT_MESSAGE', 'count': '1', 'requestId': '4', 'link': '/requests/4/chat'});
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.notif.kind.chat')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationBanner), findsNothing);
  });

  testWidgets('pop-up: a quiet repeat (more messages a moment later) shows no banner', (tester) async {
    final adapter = FakeAdapter(
      withRefresh((o) async {
        final p = o.path.replaceFirst('/api/v1', '');
        if (p == '/notifications') return (200, <Object>[]);
        if (p == '/notifications/unread-count') return (200, {'count': 0});
        if (p == '/opportunities') return (200, {'content': [], 'totalElements': 0, 'totalPages': 0, 'number': 0, 'size': 20});
        return (404, {'code': 'NOT_FOUND', 'message': p});
      }),
    );
    final c = await pumpApp(tester, adapter: adapter, store: signedInStore());
    c.read(realtimeProvider).debugEmit(
      notification: {'id': 3, 'type': 'NEW_CHAT_MESSAGE', 'count': 2, 'requestId': '4', 'link': '/requests/4/chat', 'repeat': true},
    );
    await tester.pumpAndSettle();
    expect(find.byType(NotificationBanner), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('push: changing the language tells the server, so notifications come in it; nothing when not registered', (tester) async {
    final sent = <Object?>[];
    final adapter = FakeAdapter(
      withRefresh((o) async {
        if (o.path.endsWith('/devices')) {
          sent.add(o.data);
          return (204, null);
        }
        if (o.path.endsWith('/unread-count')) return (200, {'count': 0});
        return (404, {'code': 'NOT_FOUND', 'message': o.path});
      }),
    );
    final c = await pumpApp(tester, adapter: adapter, store: signedInStore());
    PushNotifications(c).followLanguage();

    c.read(langProvider.notifier).set(Lang.ar);
    await tester.pumpAndSettle();
    expect(sent, isEmpty, reason: 'this phone has no push token');

    c.read(pushTokenProvider.notifier).state = 'tok';
    c.read(langProvider.notifier).set(Lang.en);
    c.read(langProvider.notifier).set(Lang.ar);
    await tester.pumpAndSettle();
    expect(sent, isNotEmpty);
    expect(sent.last, {'token': 'tok', 'platform': 'ANDROID', 'lang': 'ar'});
  });
}
