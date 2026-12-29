import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/files.dart';
import 'package:insider_referral/core/realtime.dart';
import 'package:insider_referral/features/chat/chat_screen.dart';
import 'package:insider_referral/features/opportunities/opportunity_providers.dart';

import 'support/app_harness.dart';
import 'support/fakes.dart';

class _Picker implements FilePicking {
  PickedFile? next = const PickedFile(name: 'shot.jpg', size: 2048, bytes: [255, 216, 255, 0]);

  @override
  Future<PickedFile?> pickPdf() async => next;

  @override
  Future<PickedFile?> pickProof() async => next;

  @override
  Future<PickedFile?> pickPhoto() async => next;
}

Map<String, Object?> _req(int id, String status) => {
  'id': id,
  'status': status,
  'disputed': false,
  'opportunity': {'id': 7, 'title': 'Backend $id', 'companyName': 'Acme'},
  'offerId': 1,
  'price': 300,
  'payoutMode': status == 'REQUESTED' || status == 'UNDER_REVIEW' ? null : 'DIRECT',
  'createdAt': '2026-11-01T10:00:00Z',
  'updatedAt': '2026-11-01T10:00:00Z',
  'referrer': {'displayName': 'Quiet Owl', 'anonymous': true, 'roleTitle': 'Backend Engineer', 'stats': {}},
  'viewerSide': 'CANDIDATE',
};

Map<String, Object?> _msg(int id, {required bool mine, String? body, bool seen = false, String? at}) => {
  'id': id,
  'requestId': 5,
  'senderRole': mine ? 'CANDIDATE' : 'REFERRER',
  'mine': mine,
  'body': body,
  'createdAt': at ?? DateTime.now().toUtc().toIso8601String(),
  'seen': seen,
};

/// A job seeker's side: request 5 is under review (chat open), request 6 completed.
class _Backend {
  final statuses = <int, String>{5: 'UNDER_REVIEW', 6: 'COMPLETED'};
  final calls = <String>[];
  final bodies = <String, Object?>{};
  final uploads = <String?>[];
  final chatSides = <String?>[];

  /// The request opens as one where I'm the referrer (the other mode).
  bool otherSide = false;

  /// Requests with "Any news from the company?" waiting for the job seeker, and when it locks (null: free, never).
  final statusChecks = <int, String?>{};
  late List<Map<String, Object?>> chat = [_msg(1, mine: false, body: 'Hi, send me your CV'), _msg(2, mine: true, body: 'Sent!')];
  final proofs = <Map<String, Object?>>[
    {'id': 1, 'type': 'REFERRAL', 'uploadedByRole': 'REFERRER', 'mine': false, 'fileId': 40, 'createdAt': '2026-11-02T10:00:00Z'},
  ];

  late final adapter = FakeAdapter(
    withRefresh((o) async {
      final p = o.path.replaceFirst('/api/v1', '');
      calls.add('${o.method} $p');
      if (p.startsWith('/chats')) chatSides.add(o.queryParameters['as'] as String?);
      bodies['${o.method} $p'] = o.data;
      if (p == '/chats') {
        return (
          200,
          [
            {'request': _req(5, statuses[5]!), 'lastMessage': chat.last, 'unread': 2, 'writable': true, 'side': 'CANDIDATE'},
          ],
        );
      }
      if (p == '/chats/unread-count') return (200, {'count': 2});
      if (p == '/notifications/unread-count') return (200, {'count': 0});
      if (p == '/requests' && o.method == 'GET') return (200, [for (final e in statuses.entries) _req(e.key, e.value)]);
      final m = RegExp(r'^/requests/(\d+)(/.*)?$').firstMatch(p);
      if (m != null) {
        final id = int.parse(m[1]!);
        final action = m[2] ?? '';
        switch ((o.method, action)) {
          case ('GET', ''):
            return (
              200,
              {
                ..._req(id, statuses[id]!),
                if (otherSide) 'viewerSide': 'REFERRER',
                if (statusChecks.containsKey(id)) 'statusCheck': true,
                if (statusChecks[id] != null) 'statusCheckLocksAt': statusChecks[id],
              },
            );
          case ('POST', '/status-check'):
            statusChecks.remove(id);
            statuses[id] = switch ((o.data as Map)['answer']) {
              'INTERVIEW' => 'INTERVIEW_SCHEDULED',
              'REJECTED' => 'NOT_SELECTED',
              _ => statuses[id]!,
            };
            return (200, _req(id, statuses[id]!));
          case ('GET', '/history'):
            return (200, [{'toStatus': statuses[id], 'actorType': 'REFERRER', 'createdAt': '2026-11-01T10:00:00Z'}]);
          case ('GET', '/chat'):
            return (200, chat);
          case ('POST', '/chat'):
            final b = o.data as Map;
            final sent = _msg(chat.length + 10, mine: true, body: b['body'] as String?)..['attachmentFileId'] = b['attachmentFileId'];
            chat = [...chat, sent];
            return (201, sent);
          case ('POST', '/chat/read'):
            return (204, null);
          case ('GET', '/proofs'):
            return (200, proofs);
          case ('POST', '/proofs'):
            final b = o.data as Map;
            final added = {'id': 2, 'type': b['type'], 'uploadedByRole': 'CANDIDATE', 'mine': true, 'fileId': b['fileId'], 'createdAt': '2026-11-03T10:00:00Z'};
            proofs.add(added);
            return (201, added);
          case ('POST', '/reports'):
            return (201, {'id': 9, 'requestId': id, 'reason': (o.data as Map)['reason'], 'status': 'OPEN'});
        }
        final chatMsg = RegExp(r'^/chat/(\d+)$').firstMatch(action);
        if (chatMsg != null) {
          final mid = int.parse(chatMsg[1]!);
          final i = chat.indexWhere((x) => x['id'] == mid);
          final changed = o.method == 'DELETE'
              ? {...chat[i], 'deleted': true, 'body': null}
              : {...chat[i], 'body': (o.data as Map)['body'], 'editedAt': DateTime.now().toUtc().toIso8601String()};
          chat = [...chat]..[i] = changed;
          return (200, changed);
        }
      }
      if (p == '/files') {
        uploads.add(o.queryParameters['purpose'] as String?);
        return (201, {'id': 70, 'purpose': o.queryParameters['purpose'], 'originalName': 'shot.jpg', 'mime': 'image/jpeg', 'size': 10});
      }
      if (p == '/skills/graph') {
        return (
          200,
          {
            'skill': {'name': 'Java'},
            'broader': [],
            'narrower': [
              {'name': 'Spring Boot'},
            ],
            'related': [
              {'name': 'Kotlin'},
            ],
          },
        );
      }
      if (p == '/opportunities') return (200, {'content': [], 'totalElements': 0, 'totalPages': 0, 'number': 0, 'size': 20});
      return (404, {'code': 'NOT_FOUND', 'message': p});
    }),
  );
}

Finder _inSheet(Finder f) => find.descendant(of: find.byType(BottomSheet), matching: f);

/// A live event reaches the screen in a microtask, then needs a frame.
Future<void> live(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

String _top(dynamic c) => c.read(routerProvider).routerDelegate.currentConfiguration.last.matchedLocation as String;

void main() {
  test('STOMP frames: written like the website, parsed back', () {
    final f = stompFrame('SEND', {'destination': '/app/chat/5/typing'}, '{}');
    expect(f, 'SEND\ndestination:/app/chat/5/typing\n\n{}\u0000');
    final parsed = parseStompFrame('\nMESSAGE\nsubscription:chat\ncontent-type:application/json\n\n{"id":1}')!;
    expect(parsed.command, 'MESSAGE');
    expect(parsed.headers['subscription'], 'chat');
    expect(parsed.body, '{"id":1}');
    expect(parseStompFrame('\n'), isNull, reason: 'heart-beats are skipped');
  });

  testWidgets("chats live in the jobs: only this mode's chats, unread on the request card, no Messages page", (tester) async {
    final b = _Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    await tester.tap(find.text(en.t('m.nav.requests')));
    await tester.pumpAndSettle();

    expect(b.chatSides, isNotEmpty);
    expect(b.chatSides.toSet(), {'CANDIDATE'}, reason: 'job-hunting mode loads only the job seeker chats');
    expect(find.byIcon(Icons.forum_outlined), findsNothing, reason: 'no Messages button any more');
    expect(find.byTooltip(en.t('m.req.chatNew', {'n': '2'})), findsOneWidget, reason: 'the request with new messages has a chat button');

    // old links to the inbox land on the Requests tab
    c.read(routerProvider).go('/chats');
    await tester.pumpAndSettle();
    expect(_top(c), '/requests');
  });

  testWidgets('a chat from the other mode asks to switch instead of opening', (tester) async {
    final b = _Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    b.otherSide = true;
    c.read(routerProvider).push('/requests/5/chat');
    await tester.pumpAndSettle();
    expect(find.byType(OtherSideChat), findsOneWidget);
    expect(find.text(en.t('m.mode.switchTo.referring')), findsOneWidget);
    expect(find.byTooltip(en.t('chat.send')), findsNothing);
    // the page took the referring colour: let its last background loads finish
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('chat: the job seeker can only read until the referrer writes first; their message unlocks the box', (tester) async {
    final b = _Backend()..chat = [];
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/requests/5/chat');
    await tester.pumpAndSettle();

    expect(find.text(en.t('m.chat.waitTitle')), findsOneWidget);
    expect(find.text(en.t('m.chat.waitingForName', {'name': 'Quiet Owl'})), findsOneWidget);
    expect(find.byTooltip(en.t('chat.send')), findsNothing, reason: 'no message box yet');

    c.read(realtimeProvider).debugEmit(chat: ChatMessage.fromJson(_msg(1, mine: false, body: 'Hi! Quick question')));
    await live(tester);
    expect(find.text('Hi! Quick question'), findsOneWidget);
    expect(find.byTooltip(en.t('chat.send')), findsOneWidget, reason: 'now they can reply');
    await tester.pump(const Duration(milliseconds: 500)); // the read mark and the request reload
    await tester.pumpAndSettle();
  });

  testWidgets('chat: read mark, send, live message + seen + typing, edit and delete my own', (tester) async {
    final b = _Backend();
    final picker = _Picker();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(), overrides: [filePickingProvider.overrideWithValue(picker)]);
    c.read(routerProvider).push('/requests/5/chat');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Hi, send me your CV'), findsOneWidget);
    expect(find.byIcon(Icons.done_rounded), findsOneWidget, reason: 'my message, not read yet');
    expect(b.bodies['POST /requests/5/chat/read'], {'lastMessageId': 1}, reason: 'read up to the newest incoming message');

    await tester.enterText(find.byType(TextField), 'Thanks a lot');
    await tester.pump();
    await tester.tap(find.byTooltip(en.t('chat.send')));
    await tester.pumpAndSettle();
    expect(b.bodies['POST /requests/5/chat'], {'body': 'Thanks a lot'});
    expect(find.text('Thanks a lot'), findsOneWidget);

    // live: the other party reads, types, and answers
    final rt = c.read(realtimeProvider);
    rt.debugEmit(read: const ReadReceipt(5, 2));
    await live(tester);
    expect(find.byIcon(Icons.done_all_rounded), findsOneWidget);
    rt.debugEmit(typing: const TypingSignal(5, ActorType.referrer));
    await live(tester);
    expect(find.text(en.t('m.chat.typingShort')), findsOneWidget);
    rt.debugEmit(chat: ChatMessage.fromJson(_msg(30, mine: false, body: 'Great, referring you today')));
    await live(tester);
    expect(find.text('Great, referring you today'), findsOneWidget);
    expect(find.text(en.t('m.chat.typingShort')), findsNothing, reason: 'the answer ends "typing…"');
    expect(find.byIcon(Icons.done_all_rounded), findsNWidgets(2), reason: 'answering means both my messages were read');
    await tester.pump(const Duration(milliseconds: 500));
    expect(b.bodies['POST /requests/5/chat/read'], {'lastMessageId': 30});

    // edit my message (within 15 minutes)
    await tester.longPress(find.text('Sent!'));
    await tester.pumpAndSettle();
    await tester.tap(_inSheet(find.text(en.t('chat.edit'))));
    await tester.pumpAndSettle();
    await tester.enterText(_inSheet(find.byType(TextField)), 'Sent the backend CV!');
    await tester.pump();
    await tester.tap(_inSheet(find.text(en.t('common.save'))));
    await tester.pumpAndSettle();
    expect(b.bodies['PATCH /requests/5/chat/2'], {'body': 'Sent the backend CV!'});
    expect(find.text('Sent the backend CV!'), findsOneWidget);
    expect(find.textContaining(en.t('chat.edited')), findsOneWidget);

    // delete it, after a confirmation
    await tester.longPress(find.text('Sent the backend CV!'));
    await tester.pumpAndSettle();
    await tester.tap(_inSheet(find.text(en.t('chat.delete'))));
    await tester.pumpAndSettle();
    await tester.tap(_inSheet(find.widgetWithText(FilledButton, en.t('chat.delete'))));
    await tester.pumpAndSettle();
    expect(b.calls, contains('DELETE /requests/5/chat/2'));
    expect(find.text(en.t('chat.youDeleted')), findsOneWidget);

    // an attachment is uploaded as CHAT_ATTACHMENT, then sent
    await tester.tap(find.byTooltip(en.t('chat.attach')));
    await tester.pumpAndSettle();
    expect(b.uploads, ['CHAT_ATTACHMENT']);
    expect(b.bodies['POST /requests/5/chat'], {'attachmentFileId': 70});
  });

  testWidgets('request page after acceptance: proofs (view + add), no rating, report a problem', (tester) async {
    final b = _Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(), overrides: [filePickingProvider.overrideWithValue(_Picker())]);
    c.read(routerProvider).push('/requests/6');
    await tester.pumpAndSettle();

    Future<void> more(String key) async {
      await tester.tap(find.byTooltip(en.t('m.j.more')));
      await tester.pumpAndSettle();
      await tester.tap(_inSheet(find.text(en.t(key))));
      await tester.pumpAndSettle();
    }

    expect(find.text(en.t('proof.title')), findsNothing, reason: 'behind the three dots');
    await more('proof.title');
    // proofs: an older referral proof still shows; only the interview invitation can be added (no type to pick)
    expect(find.text(en.t('proof.title')), findsOneWidget);
    expect(find.text(en.t('proof.type.REFERRAL')), findsOneWidget);
    await tester.ensureVisible(find.text(en.t('proof.add')));
    await tester.tap(find.text(en.t('proof.add')));
    await tester.pumpAndSettle();
    expect(b.uploads, ['PROOF']);
    expect(b.bodies['POST /requests/6/proofs'], {'type': 'INTERVIEW', 'fileId': 70});
    expect(find.text(en.t('proof.type.INTERVIEW')), findsOneWidget);

    // no rating any more
    expect(find.text(en.t('rate.titleReferrer')), findsNothing);

    // report a problem
    Navigator.pop(tester.element(find.text(en.t('proof.type.INTERVIEW')))); // close the proofs
    await tester.pump(const Duration(seconds: 5)); // and let the "uploaded" message go
    await tester.pumpAndSettle();
    await more('report.button');
    expect(_inSheet(find.text(en.t('report.reason.DID_NOT_PAY'))), findsNothing, reason: 'job seekers report a referrer');
    await tester.tap(_inSheet(find.text(en.t('report.reason.DID_NOT_REFER'))));
    await tester.enterText(_inSheet(find.byType(TextField)), 'Never sent my CV to HR');
    await tester.pump();
    await tester.tap(_inSheet(find.text(en.t('report.send'))));
    await tester.pumpAndSettle();
    expect(b.bodies['POST /requests/6/reports'], {'reason': 'DID_NOT_REFER', 'description': 'Never sent my CV to HR', 'attachmentFileIds': <int>[]});
    expect(find.text(en.t('report.sent')), findsOneWidget);
  });

  testWidgets('"Any news from the company?": not yet, I was rejected, I got an interview', (tester) async {
    final b = _Backend()
      ..statuses.addAll({7: 'REFERRED', 8: 'REFERRED', 9: 'REFERRED'})
      ..statusChecks.addAll({7: DateTime.now().add(const Duration(hours: 30)).toUtc().toIso8601String(), 8: null, 9: null});
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());

    // a paid referral: the card says when it stops new requests; "Not yet" just answers
    c.read(routerProvider).push('/requests/7');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('status-check')), findsOneWidget);
    expect(find.text(en.t('m.check.title', {'company': 'Acme'})), findsOneWidget);
    expect(find.textContaining('After that you can'), findsOneWidget);
    await tester.tap(find.text(en.t('m.check.notYet')));
    await tester.pumpAndSettle();
    expect(b.bodies['POST /requests/7/status-check'], {'answer': 'NOT_YET'});
    expect(find.text(en.t('m.check.notYetDone')), findsOneWidget);
    expect(find.byKey(const ValueKey('status-check')), findsNothing);

    // a free one: no deadline line; "I was rejected" asks first, then closes it
    c.read(routerProvider).push('/requests/8');
    await tester.pumpAndSettle();
    expect(find.textContaining('After that you can'), findsNothing);
    await tester.tap(find.text(en.t('m.check.rejected')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.check.rejectedL2')), findsOneWidget, reason: 'the referrer is not alerted');
    expect(b.calls, isNot(contains('POST /requests/8/status-check')), reason: 'nothing sent before the yes');
    await tester.tap(find.text(en.t('m.check.rejectedConfirm')));
    await tester.pumpAndSettle();
    expect(b.bodies['POST /requests/8/status-check'], {'answer': 'REJECTED'});

    // "I got an interview": the same explain-then-confirm as the interview button
    c.read(routerProvider).push('/requests/9');
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('m.check.interview')));
    await tester.pumpAndSettle();
    expect(b.calls, isNot(contains('POST /requests/9/status-check')));
    await tester.tap(_inSheet(find.byType(FilledButton)).last);
    await tester.pumpAndSettle();
    expect(b.bodies['POST /requests/9/status-check'], {'answer': 'INTERVIEW'});
  });

  test('points on hold: an unanswered question reads differently from a payment', () {
    final q = PointsBalance.fromJson({'balance': 0, 'dailyAllowance': 5, 'locked': true, 'lockedRequestId': 7, 'lockReason': 'STATUS_CHECK'});
    expect(q.lockedByQuestion, isTrue);
    expect(q.lockedRequestId, 7);
    final pay = PointsBalance.fromJson({'balance': 0, 'dailyAllowance': 5, 'locked': true, 'lockedRequestId': 3, 'lockReason': 'PAYMENT'});
    expect(pay.lockedByQuestion, isFalse);
    expect(PointsBalance.fromJson({'balance': 2, 'dailyAllowance': 5}).lockedByQuestion, isFalse);
  });

  testWidgets('jobs: a skill search shows what it includes and related skills to try', (tester) async {
    final b = _Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(opportunityFilterProvider.notifier).set(const OpportunityFilter(skill: 'Java'));
    await tester.pumpAndSettle();
    expect(find.text(en.t('skills.includes', {'list': 'Spring Boot'})), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, 'Kotlin'));
    await tester.pumpAndSettle();
    expect(c.read(opportunityFilterProvider).skill, 'Kotlin');
  });
}
