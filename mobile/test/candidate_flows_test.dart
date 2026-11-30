import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/files.dart';
import 'package:insider_referral/features/opportunities/opportunity_list_screen.dart';
import 'package:insider_referral/features/requests/request_list_screen.dart';

import 'support/app_harness.dart';
import 'support/fakes.dart';

Map<String, Object?> opp(int i, {String role = 'BACKEND'}) => {
  'id': i,
  'companyId': 1,
  'companyName': 'Acme',
  'title': 'Engineer $i',
  'roleCategory': role,
  'seniority': 'MID',
  'location': 'Cairo',
  'status': 'OPEN',
  'openOffers': 2,
  'createdAt': '2026-11-01T10:00:00Z',
};

Map<String, Object?> offer(int id, {required bool anonymous, int remaining = 3}) => {
  'offerId': id,
  'price': 200,
  'capacity': 5,
  'remainingCapacity': remaining,
  'status': remaining > 0 ? 'OPEN' : 'FULL',
  'referrer': {
    // the server sends a display name even for anonymous referrers in this fake: the app must ignore it
    'displayName': 'Mona Secret',
    'anonymous': anonymous,
    'companyName': 'Acme',
    'roleTitle': 'Backend Engineer',
    'linkedinUrl': 'https://www.linkedin.com/in/mona-secret',
    'verifiedProfile': true,
    'verifiedEmployee': true,
    'stats': {'referralsSent': 35, 'reachedInterview': 22, 'averageRating': 4.8, 'ratingCount': 12, 'ratingCountX': 0},
    'recentReviews': [
      {'stars': 5, 'comment': 'Very helpful review', 'createdAt': '2026-10-01T10:00:00Z'},
      {'stars': 4, 'comment': 'رد بسرعة', 'createdAt': '2026-10-02T10:00:00Z'},
      {'stars': 3, 'comment': 'third review hidden', 'createdAt': '2026-10-03T10:00:00Z'},
    ],
  },
};

Map<String, Object?> requestJson(int id, String status) => {
  'id': id,
  'status': status,
  'disputed': false,
  'opportunity': {'id': 7, 'title': 'Engineer $id', 'companyName': 'Acme', 'roleCategory': 'BACKEND'},
  'offerId': 1,
  'price': 200,
  'createdAt': '2026-11-01T10:00:00Z',
  'updatedAt': '2026-11-01T10:00:00Z',
  'referrer': {'displayName': 'Mona Secret', 'anonymous': true, 'roleTitle': 'QA Lead', 'stats': {}},
};

class FakePicker implements FilePicking {
  PickedFile? next;

  @override
  Future<PickedFile?> pickPdf() async => next;

  @override
  Future<PickedFile?> pickProof() async => next;
}

/// A small fake backend for the candidate side.
class Backend {
  int points = 3;
  int? defaultCv = 11;
  final created = <Map<dynamic, dynamic>>[];
  final uploads = <FormData>[];
  List<Object?> interests = [];

  /// Extra fields for opportunity 7 (internal, employmentType, applicationDeadline, deadlinePassed…).
  Map<String, Object?> opp7 = {};
  final searches = <Map<String, dynamic>>[];

  late final adapter = FakeAdapter(
    withRefresh((o) async {
      final p = o.path;
      if (p.endsWith('/opportunities') && o.method == 'GET') {
        searches.add(o.queryParameters);
        final page = int.parse('${o.queryParameters['page'] ?? 0}');
        if (o.queryParameters['q'] == 'nothing') {
          return (200, {'content': [], 'totalElements': 0, 'totalPages': 0, 'number': 0, 'size': 20});
        }
        return (
          200,
          {
            'content': [for (var i = page * 20; i < page * 20 + 20; i++) opp(i)],
            'totalElements': 40,
            'totalPages': 2,
            'number': page,
            'size': 20,
          },
        );
      }
      if (p.endsWith('/companies')) {
        return (
          200,
          [
            {'id': 1, 'name': 'Acme'},
          ],
        );
      }
      if (p.endsWith('/opportunities/7')) return (200, {...opp(7), ...opp7});
      if (p.endsWith('/opportunities/7/offers')) return (200, [offer(1, anonymous: true), offer(2, anonymous: false, remaining: 0)]);
      if (p.endsWith('/candidate/points')) {
        return (200, {'balance': points, 'dailyAllowance': 10, 'nextResetAt': '2026-11-30T22:00:00Z'});
      }
      if (p.endsWith('/candidate/profile') && o.method == 'GET') {
        return (200, {'userId': 1, 'fullName': 'Sara', 'defaultCvFileId': defaultCv, 'pointsBalance': points});
      }
      if (p.endsWith('/candidate/profile') && o.method == 'PUT') {
        defaultCv = (o.data as Map)['defaultCvFileId'] as int? ?? defaultCv;
        return (200, {'userId': 1, 'fullName': 'Sara', 'defaultCvFileId': defaultCv, 'pointsBalance': points});
      }
      if (p.endsWith('/files') && o.method == 'POST') {
        uploads.add(o.data as FormData);
        return (
          201,
          {
            'id': 50 + uploads.length,
            'purpose': o.queryParameters['purpose'],
            'originalName': 'cv.pdf',
            'mime': 'application/pdf',
            'size': 10,
          },
        );
      }
      if (p.endsWith('/requests') && o.method == 'POST') {
        created.add(o.data as Map);
        points--;
        return (201, requestJson(99, 'REQUESTED'));
      }
      if (p.endsWith('/requests') && o.method == 'GET') {
        return (200, [requestJson(1, 'UNDER_REVIEW'), requestJson(2, 'REJECTED'), requestJson(3, 'ACCEPTED')]);
      }
      if (p.endsWith('/candidate/interests') && o.method == 'GET') return (200, interests);
      if (p.endsWith('/candidate/interests') && o.method == 'PUT') {
        interests = ((o.data as Map)['interests'] as List).cast<Object?>();
        return (200, interests);
      }
      return (404, {'code': 'NOT_FOUND', 'message': p});
    }),
  );
}

/// Location of the top page, including pages pushed on top of a tab.
String path(dynamic c) => c.read(routerProvider).routerDelegate.currentConfiguration.last.matchedLocation as String;

Finder inSheet(Finder f) => find.descendant(of: find.byType(BottomSheet), matching: f);

void main() {
  testWidgets('opportunities: list, infinite scroll, filter chip, empty state with clear filters', (tester) async {
    final b = Backend();
    await pumpApp(tester, adapter: b.adapter, store: signedInStore());

    expect(find.byType(OpportunityCard), findsWidgets);
    expect(find.text('Engineer 0'), findsOneWidget);

    await tester.fling(find.text('Engineer 0'), const Offset(0, -6000), 4000);
    await tester.pumpAndSettle();
    expect(b.searches.map((q) => q['page']), containsAll([0, 1]), reason: 'scrolling to the end loads page 2');

    await tester.tap(find.text(en.t('opp.allRoles')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('roleCat.DATA')));
    await tester.pumpAndSettle();
    expect(b.searches.last['roleCategory'], 'DATA');
    expect(b.searches.last['page'], 0);

    await tester.enterText(find.byType(TextField).first, 'nothing');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text(en.t('opp.noResults')), findsOneWidget);

    await tester.tap(find.text(en.t('m.opp.clearFilters')));
    await tester.pumpAndSettle();
    expect(b.searches.last.containsKey('roleCategory'), isFalse);
    expect(find.text('Engineer 0'), findsOneWidget);
  });

  testWidgets('opportunity detail: anonymous referrers never show name or LinkedIn; 2 reviews; full offers', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();

    expect(find.text('Anonymous · Backend Engineer'), findsOneWidget);
    expect(find.text('Mona Secret'), findsOneWidget, reason: 'only the public referrer card');
    expect(find.text(en.t('req.linkedin')), findsOneWidget, reason: 'LinkedIn only on the public card');
    expect(find.text('Very helpful review'), findsNWidgets(2));
    expect(find.text('third review hidden'), findsNothing);
    expect(find.text(en.t('opp.track', {'referred': '35', 'interviews': '22'})), findsNWidgets(2));
    expect(find.text(en.t('opp.full')), findsOneWidget);
    expect(find.widgetWithText(FilledButton, en.t('opp.request')), findsOneWidget, reason: 'no button on the full offer');
  });

  testWidgets('request sheet: default CV, message, 1 point; then opens the request', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, en.t('opp.request')));
    await tester.pumpAndSettle();
    expect(inSheet(find.text(en.t('opp.requestTitle'))), findsOneWidget);
    expect(inSheet(find.textContaining('3 of 10 left')), findsOneWidget);

    await tester.enterText(inSheet(find.byType(TextField)), 'Hi, I have 3 years in Spring');
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('opp.request'))));
    await tester.pumpAndSettle();

    expect(b.created.single, {'offerId': 1, 'message': 'Hi, I have 3 years in Spring'});
    expect(b.uploads, isEmpty);
    expect(path(c), '/requests/99');
  });

  testWidgets('request sheet: another CV is checked before upload (PDF, 5 MB), then uploaded as CV', (tester) async {
    final b = Backend()..defaultCv = null;
    final picker = FakePicker();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(), overrides: [filePickingProvider.overrideWithValue(picker)]);
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, en.t('opp.request')));
    await tester.pumpAndSettle();

    final send = inSheet(find.widgetWithText(FilledButton, en.t('opp.request')));
    expect(inSheet(find.text(en.t('m.req.noCv'))), findsOneWidget);
    expect(tester.widget<FilledButton>(send).onPressed, isNull, reason: 'no CV yet');

    picker.next = const PickedFile(name: 'cv.docx', size: 1000, bytes: [1, 2, 3]);
    await tester.tap(inSheet(find.text(en.t('m.req.cvPick'))));
    await tester.pumpAndSettle();
    expect(inSheet(find.text(en.t('err.CV_MUST_BE_PDF'))), findsOneWidget);

    picker.next = const PickedFile(name: 'big.pdf', size: 6 * 1024 * 1024, bytes: [1]);
    await tester.tap(inSheet(find.text(en.t('m.req.cvPick'))));
    await tester.pumpAndSettle();
    expect(inSheet(find.text(en.t('err.CV_TOO_LARGE'))), findsOneWidget);
    expect(b.uploads, isEmpty);

    picker.next = const PickedFile(name: 'cv.pdf', size: 2048, bytes: [37, 80, 68, 70]);
    await tester.tap(inSheet(find.text(en.t('m.req.cvPick'))));
    await tester.pumpAndSettle();
    expect(inSheet(find.text('cv.pdf · 2 KB')), findsOneWidget);
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(b.uploads.single.files.single.value.filename, 'cv.pdf');
    expect(b.created.single['cvFileId'], 51);
  });

  testWidgets('request sheet: no points left -> explains and blocks', (tester) async {
    final b = Backend()..points = 0;
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, en.t('opp.request')));
    await tester.pumpAndSettle();
    expect(inSheet(find.text(en.t('err.NOT_ENOUGH_POINTS'))), findsOneWidget);
    expect(tester.widget<FilledButton>(inSheet(find.widgetWithText(FilledButton, en.t('opp.request')))).onPressed, isNull);
  });

  testWidgets('my requests: Active hides ended requests, All shows everything, tap opens the request', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).go('/candidate/requests');
    await tester.pumpAndSettle();

    expect(find.byType(RequestCard), findsNWidgets(2));
    expect(find.text(en.t('status.REJECTED')), findsNothing);
    expect(find.text('Acme · Anonymous · QA Lead · ${en.date(DateTime.parse('2026-11-01T10:00:00Z'), withTime: false)}'), findsWidgets);

    await tester.tap(find.text(en.t('req.filterAll')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('status.REJECTED')), findsOneWidget);

    await tester.tap(find.widgetWithText(RequestCard, 'Engineer 3'));
    await tester.pumpAndSettle();
    expect(path(c), '/requests/3');
  });

  testWidgets('profile: points ring, CV upload sets the default CV, interests saved on change', (tester) async {
    final b = Backend()..defaultCv = null;
    final picker = FakePicker()..next = const PickedFile(name: 'my-cv.pdf', size: 4096, bytes: [37, 80, 68, 70]);
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(), overrides: [filePickingProvider.overrideWithValue(picker)]);
    c.read(routerProvider).go('/candidate/profile');
    await tester.pumpAndSettle();

    expect(find.text('3'), findsOneWidget, reason: 'points ring');
    expect(find.text(en.t('err.CV_REQUIRED')), findsOneWidget);

    await tester.tap(find.text(en.t('m.cv.upload')));
    await tester.pumpAndSettle();
    expect(b.uploads.single.files.single.value.filename, 'my-cv.pdf');
    expect(b.defaultCv, 51);
    expect(find.text(en.t('req.openCv')), findsOneWidget);

    await tester.tap(find.text(en.t('candidate.addInterest')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('post.roleCategory')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('roleCat.MOBILE')));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('candidate.addInterest'))));
    await tester.pumpAndSettle();

    expect(b.interests, [
      {'roleCategory': 'MOBILE'},
    ]);
    expect(find.widgetWithText(InputChip, en.t('roleCat.MOBILE')), findsOneWidget);

    await tester.tap(find.byTooltip(en.t('candidate.remove')));
    await tester.pumpAndSettle();
    expect(b.interests, isEmpty);
  });

  testWidgets('opportunity details: internal / type / mode / deadline badges; no requests after the deadline', (tester) async {
    final b = Backend()
      ..opp7 = {
        'internal': true,
        'employmentType': 'FULL_TIME',
        'workMode': 'HYBRID',
        'applicationDeadline': '2026-11-01',
        'deadlinePassed': true,
      };
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();

    expect(find.text(en.t('opp.internal')), findsOneWidget);
    expect(find.text(en.t('employment.FULL_TIME')), findsOneWidget);
    expect(find.text(en.t('workMode.HYBRID')), findsOneWidget);
    expect(find.text(en.t('opp.deadlinePassed', {'d': en.date(DateTime.parse('2026-11-01'), withTime: false)})), findsOneWidget);
    expect(find.widgetWithText(FilledButton, en.t('opp.request')), findsNothing, reason: 'DEADLINE_PASSED: no request buttons');
  });

  testWidgets('follow a company: adds a company-only interest, and can be undone', (tester) async {
    final b = Backend()
      ..interests = [
        {'roleCategory': 'DATA'},
      ];
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.t('opp.followCompany', {'company': 'Acme'})));
    await tester.pumpAndSettle();
    expect(b.interests, [
      {'roleCategory': 'DATA'},
      {'companyId': 1},
    ]);
    expect(find.text(en.t('opp.followed')), findsOneWidget);

    await tester.tap(find.text(en.t('opp.unfollowCompany', {'company': 'Acme'})));
    await tester.pumpAndSettle();
    expect(b.interests, [
      {'roleCategory': 'DATA'},
    ], reason: 'other interests are kept');
  });
}
