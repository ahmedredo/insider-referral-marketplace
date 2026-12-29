import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/files.dart';
import 'package:insider_referral/features/referrer/privacy_screen.dart';
import 'package:insider_referral/features/common/link_chain.dart';
import 'package:insider_referral/features/referrer/incoming_requests_screen.dart';

import 'support/app_harness.dart';
import 'support/fakes.dart';

class FakePicker implements FilePicking {
  PickedFile? next;

  @override
  Future<PickedFile?> pickPdf() async => next;

  @override
  Future<PickedFile?> pickProof() async => next;

  @override
  Future<PickedFile?> pickPhoto() async => next;
}

Map<String, Object?> req(int id, String status, {String? deadline, String side = 'REFERRER', num price = 300}) => {
  'id': id,
  'status': status,
  'disputed': false,
  'opportunity': {'id': 7, 'title': 'Backend $id', 'companyName': 'Acme', 'specialization': 'backend-development'},
  'offerId': 1,
  'price': price,
  'payoutMode': status == 'REQUESTED' || status == 'UNDER_REVIEW' ? null : 'DIRECT',
  'message': 'Hello, I have 3 years with Spring',
  'createdAt': '2026-11-01T10:00:00Z',
  'updatedAt': '2026-11-01T10:00:00Z',
  'awaitingInterviewConfirm': deadline != null,
  'referrer': {'displayName': 'Anonymous Backend Engineer', 'anonymous': true, 'roleTitle': 'Backend Engineer', 'stats': {}},
  'viewerSide': side,
  'candidate': {
    'fullName': 'Sara Candidate',
    'linkedinUrl': 'https://www.linkedin.com/in/sara',
    'cvLabel': 'Backend',
    'cvUrl': 'https://drive.google.com/file/d/sara/view',
  },
};

Map<String, Object?> profile({String mode = 'ANONYMOUS', String payout = 'DIRECT', String? instapay = '01012345678'}) => {
  'userId': 1,
  'fullName': 'Mona Referrer',
  'companyId': 1,
  'companyName': 'Acme',
  'roleTitle': 'Backend Engineer',
  'displayMode': mode,
  'verificationStatus': 'VERIFIED',
  'payoutMode': payout,
  'instapayNumber': instapay,
  'instapayName': 'MONA R****',
  'nickname': 'Quiet Owl',
  'showRoleTitle': true,
  'stats': {'referralsSent': 4, 'reachedInterview': 2},
};

/// A small fake backend for the referrer side.
class Backend {
  /// Which side the signed-in user is on for the requests (one account can be both).
  String side = 'REFERRER';
  final statuses = <int, String>{1: 'REQUESTED', 2: 'UNDER_REVIEW', 3: 'ACCEPTED', 4: 'REFERRED'};
  /// Requests whose fee isn't the usual 300 (0 = a free referral).
  final prices = <int, num>{};
  final calls = <String>[];
  final bodies = <String, Object?>{};
  final listQueries = <Object?>[];
  final chatSides = <String?>[];
  final uploads = <FormData>[];
  bool exists = false;
  bool overdue = true;

  /// The listed commission's status; PENDING blocks posting and joining.
  String commissionStatus = 'PROOF_UPLOADED';

  /// Interview-confirmation deadlines by request id (the referrer reported an interview).
  final deadlines = <int, String>{};

  /// Requests where the referrer is asked whether to give them more time.
  final asks = <int>{};

  /// Payments by request id (GET /requests/{id}/payment is 404 without one).
  final payments = <int, Map<String, Object?>>{};

  late final adapter = FakeAdapter(
    withRefresh(role: 'REFERRER', (o) async {
      final p = o.path.replaceFirst('/api/v1', '');
      calls.add('${o.method} $p');
      bodies['${o.method} $p'] = o.data;
      final m = RegExp(r'^/requests/(\d+)(/.*)?$').firstMatch(p);
      if (m != null) {
        final id = int.parse(m[1]!);
        final action = m[2] ?? '';
        if (action.startsWith('/payment')) {
          final pay = payments[id];
          if (pay == null) return (404, {'code': 'NOT_FOUND', 'message': 'Payment'});
          switch (action) {
            case '/payment/mark-paid':
              pay['status'] = 'MARKED_PAID';
            case '/payment/confirm':
              pay['status'] = 'CONFIRMED';
          }
          return (200, pay);
        }
        switch ((o.method, action)) {
          case ('GET', ''):
            return (200, {
            ...req(id, statuses[id]!, side: side, deadline: deadlines[id], price: prices[id] ?? 300),
            if (asks.contains(id)) ...{'askToExtend': true, 'expiresAt': '2026-12-20T10:00:00Z'},
          });
          case ('GET', '/history'):
            return (
              200,
              [
                {'toStatus': 'REQUESTED', 'actorType': 'CANDIDATE', 'createdAt': '2026-11-01T10:00:00Z'},
              ],
            );
          case ('POST', '/open'):
            statuses[id] = 'UNDER_REVIEW';
          case ('POST', '/accept'):
            statuses[id] = 'ACCEPTED';
          case ('POST', '/reject'):
            statuses[id] = 'REJECTED';
          case ('POST', '/referred'):
            statuses[id] = 'REFERRED';
          case ('POST', '/extend'):
            asks.remove(id);
          case ('POST', '/cannot-refer'):
            asks.remove(id);
            statuses[id] = 'CLOSED_BY_REFERRER';
          case ('POST', '/interview'):
            statuses[id] = 'INTERVIEW_SCHEDULED';
          case ('POST', '/interview/confirm'):
            deadlines.remove(id);
            if (prices[id] == 0) statuses[id] = 'COMPLETED'; // a free referral: nothing to pay, done
          case ('POST', '/interview/dispute'):
            return (201, {'id': 3, 'reason': 'INTERVIEW_DISPUTE', 'status': 'OPEN', 'createdAt': '2026-11-02T10:00:00Z'});
        }
        return (200, {
          ...req(id, statuses[id]!, side: side, deadline: deadlines[id], price: prices[id] ?? 300),
          if (asks.contains(id)) ...{'askToExtend': true, 'expiresAt': '2026-12-20T10:00:00Z'},
        });
      }
      if (p == '/requests') {
        listQueries.add(o.queryParameters['status']);
        return (200, [for (final e in statuses.entries) req(e.key, e.value)]);
      }
      if (p == '/referrer/profile' && o.method == 'GET') return (200, profile());
      if (p == '/referrer/profile' && o.method == 'PUT') {
        final b = o.data as Map;
        // like the server: payout details are checked only when the save is about payout
        final payoutTouched = b['payoutMode'] != null || b['instapayNumber'] != null || b['instapayName'] != null;
        if (payoutTouched && (b['payoutMode'] ?? 'DIRECT') == 'DIRECT' && (b['instapayNumber'] ?? '') == '') {
          return (400, {'code': 'INSTAPAY_REQUIRED', 'message': 'Direct payout needs an InstaPay number'});
        }
        return (200, profile(mode: '${b['displayMode']}', payout: '${b['payoutMode'] ?? 'DIRECT'}'));
      }
      if (p == '/referrer/nickname-suggestions') return (200, ['Ginger Cat', 'Brave Fox']);
      if (p == '/referrer/payout-preview') {
        return (200, {'price': 200, 'directCommissionPct': 20, 'directNet': 160, 'platformCommissionPct': 25, 'platformNet': 150});
      }
      if (p == '/chats') {
        chatSides.add(o.queryParameters['as'] as String?);
        return (
          200,
          [
            {
              'request': req(2, statuses[2]!, side: side),
              'lastMessage': {'id': 9, 'requestId': 2, 'senderRole': 'CANDIDATE', 'mine': false, 'body': 'Thanks for looking!',
                'createdAt': DateTime.now().toUtc().toIso8601String(), 'seen': false},
              'unread': 1,
              'writable': true,
              'side': side,
            },
          ],
        );
      }
      if (p == '/referrer/offers') {
        return (
          200,
          [
            {
              'offerId': 1,
              'opportunity': {
                'id': 7,
                'companyId': 1,
                'companyName': 'Acme',
                'title': 'Backend 7',
                'specialization': {'code': 'backend-development', 'name': 'Backend Development'},
                'status': 'OPEN',
                'openOffers': 1,
              },
              'price': 300,
              'capacity': 5,
              'acceptedCount': 2,
              'othersReferring': 1,
              'status': 'OPEN',
              'createdAt': '2026-11-01T10:00:00Z',
            },
          ],
        );
      }
      if (p == '/offers/1/clear') return (200, {'offerId': 1, 'closedRequests': 3, 'postRemoved': false, 'othersReferring': 1});
      if (p == '/opportunities' && o.method == 'POST') {
        if (exists) return (409, {'code': 'OPPORTUNITY_EXISTS', 'message': 'This opportunity already exists — join it instead. id=42'});
        return (201, {'id': 9, 'companyId': 1, 'companyName': 'Acme', 'title': 'x', 'status': 'OPEN', 'openOffers': 1});
      }
      if (p == '/opportunities/42') {
        return (200, {'id': 42, 'companyId': 1, 'companyName': 'Acme', 'title': 'Existing', 'status': 'OPEN', 'openOffers': 1});
      }
      if (p == '/opportunities/42/offers') return (200, <Object?>[]);
      if (p == '/referrer/commissions') {
        return (
          200,
          [
            {
              'id': 5,
              'paymentId': 1,
              'requestId': 4,
              'amount': 60,
              'status': commissionStatus,
              'dueAt': '2026-11-20T10:00:00Z',
              'overdue': overdue,
              if (commissionStatus == 'PENDING' || commissionStatus == 'PROOF_REJECTED')
                'instructions': {
                  'method': 'INSTAPAY',
                  'payTo': '01112223334',
                  'payToName': 'PROLINK T***',
                  'payLink': 'https://ipn.eg/S/prolink/instapay/Ab12Cd',
                },
            },
          ],
        );
      }
      if (p == '/referrer/commissions/5/proof') {
        return (200, {'id': 5, 'paymentId': 1, 'requestId': 4, 'amount': 60, 'status': 'PROOF_UPLOADED', 'overdue': false});
      }
      if (p == '/files') {
        uploads.add(o.data as FormData);
        return (201, {'id': 70, 'purpose': o.queryParameters['purpose'], 'originalName': 'p.jpg', 'mime': 'image/jpeg', 'size': 10});
      }
      return (404, {'code': 'NOT_FOUND', 'message': p});
    }),
  );
}

Finder inSheet(Finder f) => find.descendant(of: find.byType(BottomSheet), matching: f);

/// Opens the profession picker on the post form and picks Backend Development.
Future<void> pickBackend(WidgetTester tester) async {
  await tester.ensureVisible(find.text(en.t('tx.professionPlaceholder')));
  await tester.tap(find.text(en.t('tx.professionPlaceholder')));
  await tester.pumpAndSettle();
  await tester.tap(inSheet(find.text('Software & IT')));   // fields start closed
  await tester.pumpAndSettle();
  await tester.ensureVisible(inSheet(find.text('Backend Development')));
  await tester.pumpAndSettle();
  await tester.tap(inSheet(find.text('Backend Development')));
  await tester.pumpAndSettle();
}

/// Opens "More about the job" on the post page.
Future<void> openMore(WidgetTester tester) async {
  final more = find.text(en.t('m.post.more'));
  await tester.scrollUntilVisible(more, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  await tester.tap(more);
  await tester.pumpAndSettle();
}

String top(dynamic c) => c.read(routerProvider).routerDelegate.currentConfiguration.last.matchedLocation as String;

void main() {
  testWidgets('incoming: the filter queries the server; opening a new request marks it under review', (tester) async {
    final b = Backend();
    final c = await pumpApp(
      tester,
      adapter: b.adapter,
      store: signedInStore(role: 'REFERRER')..referrerStatus = VerificationStatus.verified,
    );
    expect(top(c), '/requests', reason: 'a referrer with a confirmed company starts on the requests to review');
    expect(b.listQueries.last, ['REQUESTED', 'UNDER_REVIEW', 'ACCEPTED', 'REFERRED', 'INTERVIEW_SCHEDULED', 'PAID']);

    await tester.tap(find.byTooltip(en.t('m.req.show')));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text(en.t('m.incoming.toReview'))));
    await tester.pumpAndSettle();
    expect(b.listQueries.last, ['REQUESTED', 'UNDER_REVIEW']);

    // the first one to review shows their note and "Open CV"
    expect(find.descendant(of: find.byType(NextApplicant), matching: find.text(en.t('m.j.btn.openCv'))), findsOneWidget);
    await tester.tap(find.widgetWithText(NextApplicant, 'Backend 1'));
    await tester.pumpAndSettle();
    expect(b.calls, contains('POST /requests/1/open'));
    expect(find.text(en.t('m.j.h.r.UNDER_REVIEW')), findsOneWidget, reason: 'the referrer: open the CV, accept or not');
    expect(find.text(en.t('m.j.now.r.UNDER_REVIEW')), findsOneWidget);
    expect(find.text('Sara Candidate'), findsOneWidget);
    expect(find.text(en.t('m.j.btn.openCv')), findsOneWidget);
    expect(find.byTooltip(en.t('req.openCvNamed', {'name': 'Backend'})), findsOneWidget, reason: 'the CV link sent with the request');
    expect(find.text(en.t('m.j.s1')), findsNothing, reason: 'the steps wait behind a tap');
    await tester.ensureVisible(find.text(en.t('m.j.see')));
    await tester.tap(find.text(en.t('m.j.see')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.j.s1')), findsOneWidget, reason: 'the journey, step by step');
  });

  testWidgets('reject: feedback required for "needs improvement", reason + feedback sent', (tester) async {
    final b = Backend();
    final c = await pumpApp(
      tester,
      adapter: b.adapter,
      store: signedInStore(role: 'REFERRER'),
    );
    c.read(routerProvider).push('/requests/2');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.widgetWithText(TextButton, en.t('m.j.btn.notMatch')));
    await tester.tap(find.widgetWithText(TextButton, en.t('m.j.btn.notMatch')));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text(en.t('reason.CV_NEEDS_IMPROVEMENT'))));
    await tester.pump();
    final rejectBtn = inSheet(find.widgetWithText(FilledButton, en.t('req.reject')));
    expect(tester.widget<FilledButton>(rejectBtn).onPressed, isNull);

    await tester.enterText(inSheet(find.byType(TextField)), 'Add measurable results to each role');
    await tester.pump();
    await tester.tap(rejectBtn);
    await tester.pumpAndSettle();

    expect(b.bodies['POST /requests/2/reject'], {'reason': 'CV_NEEDS_IMPROVEMENT', 'feedback': 'Add measurable results to each role'});
    expect(find.text(en.t('status.REJECTED')), findsWidgets);
  });

  testWidgets('accept, then "sent to HR": a plain confirmation, no proof to upload', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(role: 'REFERRER'));
    c.read(routerProvider).push('/requests/2');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.widgetWithText(FilledButton, en.t('req.accept')));
    await tester.tap(find.widgetWithText(FilledButton, en.t('req.accept')));
    await tester.pumpAndSettle();
    expect(b.calls, contains('POST /requests/2/accept'));
    expect(find.text(en.t('m.j.h.r.ACCEPTED')), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(FilledButton, en.t('m.j.btn.referred')));
    await tester.tap(find.widgetWithText(FilledButton, en.t('m.j.btn.referred')));
    await tester.pumpAndSettle();
    expect(inSheet(find.text(en.t('chat.attach'))), findsNothing, reason: 'no proof option');
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('common.confirmBtn'))));
    await tester.pumpAndSettle();

    expect(b.calls.where((x) => x.startsWith('POST /files')), isEmpty);
    expect(b.calls, contains('POST /requests/2/referred'));
    expect(find.text(en.t('m.j.now.r.REFERRED')), findsOneWidget);
  });

  testWidgets('only the referrer is asked before a request closes: more time, or "I can\'t refer them"', (tester) async {
    final b = Backend()..asks.addAll({3, 4});
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(role: 'REFERRER'));

    // referred: "Any news from HR?" -> more time; the request stays referred and the question goes away
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();
    expect(find.text(en.t('req.ask.referredTitle')), findsOneWidget);
    expect(find.text(en.t('req.ask.cannotRefer')), findsNothing, reason: 'only before the referral');
    await tester.tap(find.widgetWithText(TextButton, en.t('req.ask.referredYes')));
    await tester.pumpAndSettle();
    expect(b.calls, contains('POST /requests/4/extend'));
    expect(find.text(en.t('req.ask.referredTitle')), findsNothing);
    expect(find.text(en.t('m.j.now.r.REFERRED')), findsOneWidget);

    // accepted: "Still planning to refer?" -> "I can't refer them" asks first, then closes it
    c.read(routerProvider).push('/requests/3');
    await tester.pumpAndSettle();
    expect(find.text(en.t('req.ask.acceptedTitle')), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, en.t('req.ask.cannotRefer')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('req.ask.cannotReferConfirm')), findsOneWidget);
    expect(b.calls, isNot(contains('POST /requests/3/cannot-refer')));
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(en.t('req.ask.cannotRefer'))));
    await tester.pumpAndSettle();
    expect(b.calls, contains('POST /requests/3/cannot-refer'));
    expect(find.text(en.t('req.ask.acceptedTitle')), findsNothing);
  });

  testWidgets('job seeker is never asked about more time', (tester) async {
    // the server never asks the job seeker; even if the flag came, the app shows the question to the referrer only
    final b = Backend()
      ..asks.add(4)
      ..side = 'CANDIDATE';
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(role: 'CANDIDATE'));
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();
    expect(find.text(en.t('req.ask.referredTitle')), findsNothing);
  });

  testWidgets('candidate: "I got an interview" explains the payment before confirming', (tester) async {
    final b = Backend()..side = 'CANDIDATE';
    final c = await pumpApp(tester, adapter: FakeAdapter(withRefresh(b.adapter.handler)), store: signedInStore());
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();

    expect(find.text(en.t('m.j.now.c.REFERRED')), findsOneWidget);
    expect(find.textContaining('Mona'), findsNothing, reason: 'the referrer stays anonymous');
    expect(find.text(en.t('m.j.btn.openCv')), findsNothing, reason: 'candidates never see the candidate block');

    await tester.ensureVisible(find.widgetWithText(FilledButton, en.t('m.j.btn.gotInterview')));
    await tester.tap(find.widgetWithText(FilledButton, en.t('m.j.btn.gotInterview')));
    await tester.pumpAndSettle();
    expect(inSheet(find.text(en.t('m.j.sheet.c.title'))), findsOneWidget);
    expect(inSheet(find.textContaining(en.money(300))), findsOneWidget, reason: 'says what it costs before confirming');
    expect(inSheet(find.text(en.t('m.j.sheet.c.l2'))), findsOneWidget, reason: 'and that the points are on hold');
    expect(inSheet(find.textContaining('now and ask how to prepare')), findsOneWidget, reason: 'the reward: the chat with the referrer');
    expect(b.calls, isNot(contains('POST /requests/4/interview')));
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('m.j.btn.yesGotIt'))));
    await tester.pumpAndSettle();
    expect(b.calls, contains('POST /requests/4/interview'));
  });

  testWidgets('job seeker confirms the interview the referrer reported; then the payment shows', (tester) async {
    final b = Backend()
      ..side = 'CANDIDATE'
      ..statuses[4] = 'INTERVIEW_SCHEDULED'
      ..deadlines[4] = '2026-12-10T10:00:00Z'
      ..payments[4] = {'id': 1, 'requestId': 4, 'mode': 'DIRECT', 'status': 'DUE', 'amount': 300};
    final c = await pumpApp(tester, adapter: FakeAdapter(withRefresh(b.adapter.handler)), store: signedInStore());
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();

    final pay = en.t('m.pay.title', {'name': en.t('m.j.yourReferrer'), 'amount': en.money(300)});
    expect(find.text(pay), findsNothing, reason: 'nothing is due before the job seeker confirms');
    expect(find.widgetWithText(TextButton, en.t('m.j.btn.noInterview')), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, en.t('m.j.btn.confirmInterview')));
    await tester.tap(find.widgetWithText(FilledButton, en.t('m.j.btn.confirmInterview')));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('m.j.btn.yesGotIt'))));
    await tester.pumpAndSettle();
    expect(b.calls, contains('POST /requests/4/interview/confirm'));
    expect(find.text(pay), findsOneWidget, reason: 'the payment is the open step now');
  });

  testWidgets('free referral: "Free", nothing to pay when confirming the interview, then done (no payment step)', (tester) async {
    final b = Backend()
      ..side = 'CANDIDATE'
      ..statuses[4] = 'INTERVIEW_SCHEDULED'
      ..deadlines[4] = '2026-12-10T10:00:00Z'
      ..prices[4] = 0;
    final c = await pumpApp(tester, adapter: FakeAdapter(withRefresh(b.adapter.handler)), store: signedInStore());
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();

    expect(find.text(en.t('req.freeReferral')), findsOneWidget);
    expect(find.textContaining("It's a free referral, so there's nothing to pay"), findsOneWidget);
    await tester.tap(find.text(en.t('m.j.see')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.j.s5.free')), findsOneWidget, reason: 'the fee step says there is none');
    await tester.ensureVisible(find.widgetWithText(FilledButton, en.t('m.j.btn.confirmInterview')));
    await tester.tap(find.widgetWithText(FilledButton, en.t('m.j.btn.confirmInterview')));
    await tester.pumpAndSettle();
    expect(inSheet(find.text(en.t('m.j.sheet.c.l2.free'))), findsOneWidget, reason: 'no "points on hold" or fee');
    expect(inSheet(find.textContaining('ask how to prepare')), findsNothing, reason: 'a free referral ends at once');
    expect(inSheet(find.text(en.t('m.j.sheet.c.l2'))), findsNothing);
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('m.j.btn.yesGotIt'))));
    await tester.pumpAndSettle();
    expect(b.calls, contains('POST /requests/4/interview/confirm'));
    expect(b.calls.where((x) => x.contains('/payment')), isEmpty, reason: 'a free referral has no payment');
    expect(find.text(en.t('m.pay.congrats')), findsNothing);
    expect(find.text(en.t('m.j.done.c')), findsOneWidget);
  });

  testWidgets('job seeker says the interview did not happen: optional details, sent to our team', (tester) async {
    final b = Backend()
      ..side = 'CANDIDATE'
      ..statuses[4] = 'INTERVIEW_SCHEDULED'
      ..deadlines[4] = '2026-12-10T10:00:00Z';
    final c = await pumpApp(tester, adapter: FakeAdapter(withRefresh(b.adapter.handler)), store: signedInStore());
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.widgetWithText(TextButton, en.t('m.j.btn.noInterview')));
    await tester.tap(find.widgetWithText(TextButton, en.t('m.j.btn.noInterview')));
    await tester.pumpAndSettle();
    await tester.enterText(inSheet(find.byType(TextField)), 'HR never called');
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('common.submit'))));
    await tester.pumpAndSettle();
    expect(b.bodies['POST /requests/4/interview/dispute'], {'description': 'HR never called'});
    expect(find.text(en.t('report.sent')), findsOneWidget);
  });

  testWidgets('payment, job seeker: where to pay, the InstaPay name, then the screenshot', (tester) async {
    final b = Backend()
      ..side = 'CANDIDATE'
      ..statuses[4] = 'INTERVIEW_SCHEDULED'
      ..payments[4] = {
        'id': 1,
        'requestId': 4,
        'mode': 'DIRECT',
        'status': 'DUE',
        'amount': 300,
        'instructions': {'method': 'INSTAPAY', 'payTo': '01011112222', 'payToName': 'MONA R****'},
      };
    final picker = FakePicker()..next = const PickedFile(name: 'transfer.jpg', size: 2048, bytes: [255, 216, 255, 0]);
    final c = await pumpApp(
      tester,
      adapter: FakeAdapter(withRefresh(b.adapter.handler)),
      store: signedInStore(),
      overrides: [filePickingProvider.overrideWithValue(picker)],
    );
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();

    expect(find.text(en.t('m.pay.title', {'name': en.t('m.j.yourReferrer'), 'amount': en.money(300)})), findsOneWidget);
    expect(find.text('01011112222'), findsOneWidget);
    expect(find.textContaining('MONA R****'), findsOneWidget);
    expect(find.text(en.t('m.pay.check')), findsOneWidget);
    expect(find.text(en.t('pay.confirmReceived')), findsNothing, reason: 'that is the referrer\'s button');

    await tester.ensureVisible(find.text(en.t('pay.uploadScreenshot')));
    await tester.tap(find.text(en.t('pay.uploadScreenshot')));
    await tester.pumpAndSettle();
    expect(b.uploads.single.files.single.value.contentType.toString(), 'image/jpeg');
    expect(b.bodies['POST /requests/4/payment/mark-paid'], {'fileId': 70});
    expect(find.textContaining('to confirm the money arrived'), findsOneWidget);
    expect(find.text('01011112222'), findsNothing, reason: 'nothing more to pay');
  });

  testWidgets('journey: once there is an interview there is no "no interview" way out; the payment is the open step', (tester) async {
    final b = Backend()
      ..side = 'CANDIDATE'
      ..statuses[4] = 'INTERVIEW_SCHEDULED'
      ..payments[4] = {'id': 1, 'requestId': 4, 'mode': 'DIRECT', 'status': 'DUE', 'amount': 300};
    final c = await pumpApp(tester, adapter: FakeAdapter(withRefresh(b.adapter.handler)), store: signedInStore());
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();

    expect(find.text(en.t('m.pay.title', {'name': en.t('m.j.yourReferrer'), 'amount': en.money(300)})), findsOneWidget);
    await tester.tap(find.text(en.t('m.j.see')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.j.s5')), findsOneWidget);
    expect(find.text(en.t('m.j.btn.noInterview')), findsNothing);
    expect(find.text(en.t('m.j.btn.gotInterview')), findsNothing);
  });

  testWidgets('payment, referrer: the net after commission; confirm what the job seeker sent', (tester) async {
    final b = Backend()
      ..statuses[4] = 'INTERVIEW_SCHEDULED'
      ..payments[4] = {
        'id': 1,
        'requestId': 4,
        'mode': 'DIRECT',
        'status': 'MARKED_PAID',
        'amount': 300,
        'commissionPct': 20,
        'commissionAmount': 60,
        'referrerNet': 240,
      };
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(role: 'REFERRER'));
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();

    expect(find.text(en.money(240)), findsOneWidget);
    expect(find.text(en.t('pay.candidateMarked')), findsOneWidget);
    expect(find.text(en.t('pay.remind')), findsNothing, reason: 'already marked as paid');

    await tester.ensureVisible(find.widgetWithText(FilledButton, en.t('pay.confirmReceived')));
    await tester.tap(find.widgetWithText(FilledButton, en.t('pay.confirmReceived')));
    await tester.pumpAndSettle();
    expect(inSheet(find.text(en.t('pay.confirmQuestion'))), findsOneWidget);
    expect(b.calls, isNot(contains('POST /requests/4/payment/confirm')), reason: 'asks first');
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('pay.confirmReceived'))));
    await tester.pumpAndSettle();
    expect(b.calls, contains('POST /requests/4/payment/confirm'));
    expect(find.text(en.t('pay.commissionCreated')), findsOneWidget);
  });

  testWidgets('my posts: the chain shows how many got an interview, CLEAR explains what closes first', (tester) async {
    final b = Backend();
    final c = await pumpApp(
      tester,
      adapter: b.adapter,
      store: signedInStore(role: 'REFERRER'),
    );
    c.read(routerProvider).go('/referrer/offers');
    await tester.pumpAndSettle();

    expect(find.text(en.t('offers.accepted', {'n': '2', 'cap': '5'})), findsOneWidget);
    final chain = tester.widget<LinkChain>(find.byType(LinkChain));
    expect((chain.count, chain.done), (5, 2));

    await tester.tap(find.byTooltip(en.t('m.posts.more')));
    await tester.pumpAndSettle();
    expect(inSheet(find.textContaining(en.t('offers.othersOne'))), findsOneWidget, reason: 'a colleague also refers on the post');

    await tester.tap(find.text(en.t('offers.clear')));
    await tester.pumpAndSettle();
    expect(
      inSheet(find.text('${en.t('offers.clearConfirm')}\n\n${en.t('offers.postStays', {'n': '1'})}')),
      findsOneWidget,
      reason: 'explains what closes and that the post stays for the colleague',
    );
    expect(b.calls, isNot(contains('POST /offers/1/clear')));
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('offers.clear'))));
    await tester.pumpAndSettle();
    expect(b.calls, contains('POST /offers/1/clear'));
    expect(find.text('${en.t('offers.cleared', {'n': '3'})}\n${en.t('offers.keptPost', {'n': '1'})}'), findsOneWidget);
  });

  testWidgets('my posts: the conversations of a post open from the post, with unread; only referring chats load', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(role: 'REFERRER'));
    c.read(routerProvider).go('/referrer/offers');
    await tester.pumpAndSettle();

    expect(b.chatSides.toSet(), {'REFERRER'});
    await tester.tap(find.byTooltip(en.list([en.t('m.jc.title'), en.t('inbox.unread', {'n': '1'})])));
    await tester.pumpAndSettle();
    expect(inSheet(find.text('Thanks for looking!')), findsOneWidget, reason: 'the last message from the candidate');
    await tester.tap(inSheet(find.text('Thanks for looking!')));
    await tester.pumpAndSettle();
    expect(c.read(routerProvider).routerDelegate.currentConfiguration.last.matchedLocation, '/requests/2/chat');
  });

  testWidgets('post: OPPORTUNITY_EXISTS offers "join instead" and opens the existing one', (tester) async {
    final b = Backend()..exists = true;
    final c = await pumpApp(
      tester,
      adapter: b.adapter,
      store: signedInStore(role: 'REFERRER'),
    );
    c.read(routerProvider).go('/referrer/post');
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, en.t('post.jobTitle')), 'Senior Backend');
    await tester.enterText(find.widgetWithText(TextFormField, en.t('post.jobLink')), 'https://jobs.acme.com/1');
    await pickBackend(tester);
    final where = find.text(en.t('opp.location'));
    expect(where, findsNothing, reason: 'the optional details wait behind a tap');
    await openMore(tester);
    await tester.ensureVisible(where);
    await tester.pumpAndSettle();
    await tester.tap(where);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Giza'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, en.t('m.post.submit')));
    await tester.pumpAndSettle();

    final sent = b.bodies['POST /opportunities'] as Map;
    expect(sent['title'], 'Senior Backend');
    expect(sent['location'], 'Giza', reason: 'picked from the same cities as the jobs filter');
    expect(sent['specialization'], 'backend-development');
    expect(sent['price'], 200);
    expect(sent['capacity'], 10);
    expect(find.text(en.t('post.exists')), findsOneWidget);

    await tester.tap(find.text(en.t('m.post.joinInstead')));
    await tester.pumpAndSettle();
    expect(top(c), '/opportunities/42');
    expect(find.text(en.t('post.join')), findsWidgets, reason: 'verified referrer of the same company can join');
  });

  testWidgets('settings › how job seekers see you: the preview follows nickname, anonymity and job title', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(role: 'REFERRER'));
    c.read(routerProvider).go('/settings/privacy');
    await tester.pumpAndSettle();

    Finder preview(String text) => find.descendant(of: find.byType(SeenAsCard), matching: find.text(text));
    expect(preview('Quiet Owl'), findsOneWidget, reason: 'anonymous: shown by nickname');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, en.t('common.save'))).onPressed, isNull,
        reason: 'nothing to save yet');
    await tester.tap(find.text('Brave Fox'));
    await tester.pump();
    expect(preview('Brave Fox'), findsOneWidget, reason: 'a suggested nickname fills the field');

    await tester.tap(find.text(en.t('m.privacy.public')));
    await tester.pumpAndSettle();
    expect(preview('Mona Referrer'), findsOneWidget);
    expect(find.widgetWithText(TextField, en.t('ref.nickname')), findsNothing, reason: 'nickname only when anonymous');

    expect(preview('Backend Engineer, Acme'), findsOneWidget);
    await tester.tap(find.text(en.t('m.privacy.showTitle')));
    await tester.pumpAndSettle();
    expect(preview('Acme'), findsOneWidget, reason: 'job title hidden from job seekers');

    await tester.tap(find.widgetWithText(FilledButton, en.t('common.save')));
    await tester.pumpAndSettle();
    final sent = b.bodies['PUT /referrer/profile'] as Map;
    expect(sent['displayMode'], 'PUBLIC');
    expect(sent['showRoleTitle'], isFalse);
    expect(sent.containsKey('payoutMode'), isFalse, reason: 'only the privacy choices are sent');
  });

  testWidgets('profile: payout net amount; InstaPay name checked while typing', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(role: 'REFERRER'));
    c.read(routerProvider).go('/referrer/profile');
    await tester.pumpAndSettle();

    expect(find.text(en.t('m.payout.net', {'price': '200', 'net': '160'})), findsOneWidget);
    expect(find.widgetWithText(TextField, en.t('ref.nickname')), findsNothing, reason: 'privacy lives in Settings now');

    await tester.enterText(find.widgetWithText(TextField, en.t('ref.instapayName')), 'mona reda');
    await tester.pump();
    expect(find.text(en.t('err.INVALID_INSTAPAY_NAME')), findsOneWidget, reason: 'checked while typing');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, en.t('common.save'))).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, en.t('ref.instapayName')), 'mona r****');
    await tester.pump();
    expect(find.text('MONA R****'), findsOneWidget, reason: 'typed in capitals, like InstaPay shows it');

    await tester.enterText(find.widgetWithText(TextField, en.t('ref.instapay')), '');
    await tester.tap(find.widgetWithText(FilledButton, en.t('common.save')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.INSTAPAY_REQUIRED')), findsOneWidget);
    final sent = b.bodies['PUT /referrer/profile'] as Map;
    expect(sent['instapayNumber'], '', reason: 'the cleared number is sent, so the server can say it is needed');
    expect(sent.containsKey('instapayName') ? sent['instapayName'] : null, isNull, reason: 'unchanged, so not sent');
    expect(sent['payoutMode'], isNull, reason: 'unchanged, so not sent');
  });

  testWidgets('settings › how job seekers see you: choose a nickname picture (uploaded as PHOTO)', (tester) async {
    final b = Backend();
    final picker = FakePicker()..next = const PickedFile(name: 'cat.jpg', size: 2048, bytes: [255, 216, 255, 0]);
    final c = await pumpApp(
      tester,
      adapter: b.adapter,
      store: signedInStore(role: 'REFERRER'),
      overrides: [filePickingProvider.overrideWithValue(picker)],
    );
    c.read(routerProvider).go('/settings/privacy');
    await tester.pumpAndSettle();

    final row = find.ancestor(of: find.text(en.t('ref.nickPhoto')), matching: find.byType(Row)).first;
    await tester.ensureVisible(row);
    await tester.tap(find.descendant(of: row, matching: find.text(en.t('m.ref.choosePhoto'))));
    await tester.pumpAndSettle();

    expect(b.uploads.single.files.single.value.contentType.toString(), 'image/jpeg');
    expect(b.calls.firstWhere((x) => x.startsWith('POST /files')), 'POST /files');
    expect(b.bodies['PUT /referrer/profile'], {'nickPhotoFileId': 70}, reason: 'only the picture changes');
    expect(find.text(en.t('ref.photoSaved')), findsOneWidget);
  });

  testWidgets('payment through ProLink before our number is set: says the details aren\'t ready', (tester) async {
    final b = Backend()
      ..side = 'CANDIDATE'
      ..statuses[4] = 'INTERVIEW_SCHEDULED'
      ..payments[4] = {
        'id': 1,
        'requestId': 4,
        'mode': 'PLATFORM',
        'status': 'DUE',
        'amount': 300,
        'instructions': {'method': 'INSTAPAY'},
      };
    final c = await pumpApp(tester, adapter: FakeAdapter(withRefresh(b.adapter.handler)), store: signedInStore());
    c.read(routerProvider).push('/requests/4');
    await tester.pumpAndSettle();

    expect(find.text(en.t('m.pay.title', {'name': 'ProLink', 'amount': en.money(300)})), findsOneWidget);
    expect(find.text(en.t('pay.detailsMissing')), findsOneWidget);
    expect(find.text('—'), findsNothing);
    expect(find.text(en.t('pay.openInstapay')), findsNothing);
  });

  testWidgets('commissions: overdue banner; proof upload', (tester) async {
    final b = Backend()..commissionStatus = 'PENDING';
    final picker = FakePicker()..next = const PickedFile(name: 'transfer.pdf', size: 3000, bytes: [37, 80, 68, 70]);
    final c = await pumpApp(
      tester,
      adapter: b.adapter,
      store: signedInStore(role: 'REFERRER'),
      overrides: [filePickingProvider.overrideWithValue(picker)],
    );
    c.read(routerProvider).push('/referrer/commissions');
    await tester.pumpAndSettle();

    expect(find.text(en.t('comm.overdueBlock')), findsOneWidget);
    expect(find.text(en.t('comm.overdue')), findsOneWidget);
    // where to send it: our InstaPay, the name InstaPay shows, and a button that opens InstaPay
    expect(find.text('01112223334'), findsOneWidget);
    expect(find.textContaining('PROLINK T***'), findsOneWidget);
    expect(find.text(en.t('pay.openInstapay')), findsOneWidget);
    b.overdue = false;
    await tester.tap(find.text(en.t('comm.uploadProof')));
    await tester.pumpAndSettle();
    expect(b.uploads.single.files.single.value.contentType.toString(), 'application/pdf');
    expect(b.bodies['POST /referrer/commissions/5/proof'], {'fileId': 70});
    expect(find.text(en.t('comm.proofSent')), findsOneWidget);
  });

  testWidgets('post: a commission without proof blocks posting and links to commissions', (tester) async {
    final b = Backend()..commissionStatus = 'PENDING';
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(role: 'REFERRER'));
    c.read(routerProvider).go('/referrer/post');
    await tester.pumpAndSettle();

    expect(find.text(en.t('m.commission.hold', {'amount': en.money(60)})), findsOneWidget);
    expect(find.text(en.t('m.post.submit')), findsNothing, reason: 'only what to do first');
    expect(find.widgetWithText(TextFormField, en.t('post.jobTitle')), findsNothing);
    await tester.tap(find.text(en.t('m.commission.payNow')));
    await tester.pumpAndSettle();
    expect(c.read(routerProvider).routerDelegate.currentConfiguration.last.matchedLocation, '/referrer/commissions');
  });

  testWidgets('post: profession and (for public roles) the job link are required; the link is hidden for internal roles', (tester) async {
    final b = Backend();
    final c = await pumpApp(
      tester,
      adapter: b.adapter,
      store: signedInStore(role: 'REFERRER'),
    );
    c.read(routerProvider).go('/referrer/post');
    await tester.pumpAndSettle();

    final linkLabel = en.t('post.jobLink');
    await tester.enterText(find.widgetWithText(TextFormField, en.t('post.jobTitle')), 'Platform Engineer');
    expect(find.widgetWithText(TextFormField, linkLabel), findsOneWidget, reason: 'public role: link field');
    await tester.tap(find.widgetWithText(FilledButton, en.t('m.post.submit')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.val.required')), findsWidgets, reason: 'a public role needs its job link');
    expect(find.text(en.t('tx.professionRequired')), findsOneWidget);
    expect(b.calls, isNot(contains('POST /opportunities')));
    await tester.enterText(find.widgetWithText(TextFormField, linkLabel), 'not a link');
    await pickBackend(tester);

    await tester.ensureVisible(find.text(en.t('post.internal')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('post.internal')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, linkLabel), findsNothing, reason: 'internal role: no link field');
    await openMore(tester);
    await tester.ensureVisible(find.text(en.t('post.employmentType')));
    await tester.tap(find.text(en.t('post.employmentType')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('employment.FULL_TIME')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(en.t('post.workMode')));
    await tester.tap(find.text(en.t('post.workMode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('workMode.REMOTE')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, en.t('m.post.submit')));
    await tester.pumpAndSettle();

    final sent = b.bodies['POST /opportunities'] as Map;
    expect(sent['internal'], isTrue);
    expect(sent['specialization'], 'backend-development');
    expect(sent.containsKey('jobLink'), isFalse);
    expect(sent['employmentType'], 'FULL_TIME');
    expect(sent['workMode'], 'REMOTE');
  });

  testWidgets('one account, both sides: a request I received opens as the referrer, nothing is switched', (tester) async {
    var switchCalls = 0;
    final adapter = FakeAdapter(
      withRefresh(roles: ['CANDIDATE', 'REFERRER'], (o) async {
        if (o.path.endsWith('/auth/switch-role')) switchCalls++;
        if (o.path.endsWith('/referrer/profile')) {
          return (
            200,
            {'userId': 1, 'fullName': 'S', 'verificationStatus': 'VERIFIED', 'displayMode': 'ANONYMOUS', 'payoutMode': 'DIRECT'},
          );
        }
        if (o.path.endsWith('/requests/1') && o.method == 'GET') return (200, req(1, 'UNDER_REVIEW'));
        if (o.path.endsWith('/requests/1/history')) return (200, <Object?>[]);
        return (404, {'code': 'NOT_FOUND', 'message': ''});
      }),
    );
    final c = await pumpApp(
      tester,
      adapter: adapter,
      store: signedInStore(roles: ['CANDIDATE', 'REFERRER']),
    );
    c.read(routerProvider).push('/requests/1');
    await tester.pumpAndSettle();

    expect(switchCalls, 0);
    expect(top(c), '/requests/1');
    expect(find.text('Sara Candidate'), findsOneWidget);
    expect(find.text(en.t('req.accept')), findsOneWidget);
  });
}
