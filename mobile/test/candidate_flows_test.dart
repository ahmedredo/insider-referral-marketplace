import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insider_referral/app/router.dart';
import 'package:insider_referral/core/files.dart';
import 'package:insider_referral/core/privacy.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/features/common/link_chain.dart';
import 'package:insider_referral/features/opportunities/opportunity_list_screen.dart';
import 'package:insider_referral/features/requests/request_list_screen.dart';

import 'support/app_harness.dart';
import 'support/fakes.dart';

Map<String, Object?> opp(int i, {String specialization = 'backend-development'}) => {
  'id': i,
  'companyId': 1,
  'companyName': 'Acme',
  'title': 'Engineer $i',
  'field': {'code': 'software-and-it', 'name': 'Software & IT'},
  'specialization': {'code': specialization, 'name': 'Backend Development'},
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
    // like the server: the real name for public referrers, "Anonymous <role>" for anonymous ones without a nickname
    'displayName': anonymous ? 'Anonymous Backend Engineer' : 'Mona Secret',
    'anonymous': anonymous,
    'companyName': 'Acme',
    'roleTitle': 'Backend Engineer',
    'linkedinUrl': 'https://www.linkedin.com/in/mona-secret',
    'verifiedProfile': true,
    'verifiedEmployee': true,
    'stats': {'referralsSent': 35, 'reachedInterview': 22},
  },
};

Map<String, Object?> requestJson(int id, String status) => {
  'id': id,
  'status': status,
  'disputed': false,
  'opportunity': {'id': 7, 'title': 'Engineer $id', 'companyName': 'Acme', 'specialization': 'backend-development'},
  'offerId': 1,
  'price': 200,
  'createdAt': '2026-11-01T10:00:00Z',
  'updatedAt': '2026-11-01T10:00:00Z',
  'referrer': {'displayName': 'Anonymous QA Lead', 'anonymous': true, 'roleTitle': 'QA Lead', 'stats': {}},
};

class FakePicker implements FilePicking {
  PickedFile? next;

  @override
  Future<PickedFile?> pickPdf() async => next;

  @override
  Future<PickedFile?> pickProof() async => next;

  @override
  Future<PickedFile?> pickPhoto() async => next;
}

/// A small fake backend for the candidate side.
class Backend {
  int points = 3;

  /// The request whose unpaid interview puts the points on hold (null = not on hold).
  int? lockedBy;

  /// Saved CV links (GET/POST /candidate/cvs, listed on the profile).
  List<Map<String, Object?>> cvs = [
    {'id': 11, 'label': 'Backend', 'url': 'https://drive.google.com/file/d/backend/view'},
  ];
  final created = <Map<dynamic, dynamic>>[];
  final uploads = <FormData>[];
  final profileUpdates = <Map<dynamic, dynamic>>[];
  int? photoFileId;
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
        return (
          200,
          {
            'balance': lockedBy == null ? points : 0,
            'dailyAllowance': 10,
            'nextResetAt': '2026-11-30T22:00:00Z',
            'locked': lockedBy != null,
            'lockedRequestId': lockedBy,
          },
        );
      }
      if (p.endsWith('/candidate/profile') && o.method == 'GET') {
        return (200, {'userId': 1, 'fullName': 'Sara', 'photoFileId': photoFileId, 'cvs': cvs, 'pointsBalance': points});
      }
      if (p.endsWith('/candidate/profile') && o.method == 'PUT') {
        profileUpdates.add(o.data as Map);
        photoFileId = (o.data as Map)['photoFileId'] as int? ?? photoFileId;
        return (200, {'userId': 1, 'fullName': 'Sara', 'photoFileId': photoFileId, 'cvs': cvs, 'pointsBalance': points});
      }
      if (p.endsWith('/candidate/cvs') && o.method == 'POST') {
        final body = o.data as Map;
        if (!'${body['url']}'.startsWith('https://')) return (400, {'code': 'INVALID_CV_URL', 'message': 'https only'});
        final cv = {'id': 20 + cvs.length, 'label': body['label'], 'url': body['url']};
        cvs = [...cvs, cv];
        return (201, cv);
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
  testWidgets('account page: no Set password / Change password (people sign in with Google)', (tester) async {
    final c = await pumpApp(tester, adapter: Backend().adapter, store: signedInStore());
    c.read(routerProvider).go('/account');
    await tester.pumpAndSettle();
    expect(find.text(en.t('setup.continue')), findsOneWidget, reason: 'the account page is open');
    expect(find.text(en.t('pw.setTitle')), findsNothing);
    expect(find.text(en.t('pw.changeTitle')), findsNothing);
    expect(find.byIcon(Icons.password_rounded), findsNothing);
  });

  testWidgets('opportunities: list, infinite scroll, the filters page, empty state with clear filters', (tester) async {
    final b = Backend();
    await pumpApp(tester, adapter: b.adapter, store: signedInStore());

    expect(find.byType(OpportunityCard), findsWidgets);
    expect(find.text('Engineer 0'), findsOneWidget);

    await tester.fling(find.text('Engineer 0'), const Offset(0, -6000), 4000);
    await tester.pumpAndSettle();
    expect(b.searches.map((q) => q['page']), containsAll([0, 1]), reason: 'scrolling to the end loads page 2');

    await tester.tap(find.byTooltip(en.t('m.filters.title')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('tx.profession')));
    await tester.pumpAndSettle();
    expect(find.text('Data Engineering'), findsNothing, reason: 'fields start closed');
    await tester.tap(find.text('Data & AI'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data Engineering'));
    await tester.pumpAndSettle();
    expect(find.text('Data Engineering'), findsOneWidget, reason: 'the row shows the chosen profession');
    expect(b.searches.last.containsKey('specialization'), isFalse, reason: 'nothing changes before "Show jobs"');
    await tester.tap(find.text(en.t('m.filters.show')));
    await tester.pumpAndSettle();
    expect(b.searches.last['specialization'], 'data-engineering');
    expect(find.byTooltip(en.t('m.filters.on', {'n': '1'})), findsOneWidget, reason: 'the button says a filter is on');
    expect(b.searches.last['page'], 0);

    await tester.enterText(find.byType(TextField).first, 'nothing');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text(en.t('opp.noResults')), findsOneWidget);

    await tester.tap(find.text(en.t('m.opp.clearFilters')));
    await tester.pumpAndSettle();
    expect(b.searches.last.containsKey('specialization'), isFalse);
    expect(find.text('Engineer 0'), findsOneWidget);
  });

  testWidgets('opportunities: the location filter is a list of Egypt\'s cities with a search box', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).go('/opportunities');
    await tester.pumpAndSettle();
    // the City row of the filters page opens the list
    Future<void> open() async {
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(en.t('m.filters.city')), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text(en.t('m.filters.city')));
      await tester.pumpAndSettle();
    }

    Future<void> show() async {
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.t('m.filters.show')));
      await tester.pumpAndSettle();
    }

    await open();
    expect(inSheet(find.text('Cairo')), findsOneWidget);
    expect(inSheet(find.text('Giza')), findsOneWidget);
    await tester.enterText(inSheet(find.byType(TextField)), 'الاسكندريه');
    await tester.pumpAndSettle();
    expect(inSheet(find.text('Alexandria')), findsNothing, reason: 'the English app searches English names');
    await tester.enterText(inSheet(find.byType(TextField)), 'alex');
    await tester.pumpAndSettle();
    expect(inSheet(find.text('Cairo')), findsNothing);
    await tester.tap(inSheet(find.text('Alexandria')));
    await show();
    expect(b.searches.last['location'], 'Alexandria');

    // a place that isn't in the list
    await open();
    await tester.enterText(inSheet(find.byType(TextField)), 'Maadi');
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text(en.t('m.opp.useTyped', {'text': 'Maadi'}))));
    await show();
    expect(b.searches.last['location'], 'Maadi');

    await open();
    await tester.tap(inSheet(find.text(en.t('opp.anyLocation'))));
    await show();
    expect(b.searches.last['location'], anyOf(isNull, isEmpty));
  });

  testWidgets('opportunity detail: anonymous referrers never show their name, no referrer LinkedIn; no ratings; full offers', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();

    expect(find.text(referrerLabel(PublicReferrer.fromJson(offer(1, anonymous: true)['referrer']! as Map<String, Object?>), en)), findsOneWidget);
    expect(find.text('Mona Secret'), findsOneWidget, reason: 'only the public referrer card');
    expect(find.text(en.t('req.linkedin')), findsNothing, reason: 'job seekers never see a referrer\'s LinkedIn, even a public one');
    expect(find.byIcon(Icons.star_rounded), findsNothing, reason: 'ratings are gone');
    final track = find.text(en.t('opp.track', {'referred': '35', 'interviews': '22'}));
    expect(track, findsOneWidget, reason: 'only the picked referrer shows more');
    expect(find.text(en.t('opp.full')), findsOneWidget, reason: 'the other one is full');
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, en.t('signup.continue'))).onPressed, isNotNull);
    await tester.tap(find.text('Mona Secret'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, en.t('signup.continue'))).onPressed, isNull, reason: 'a full offer cannot be asked');
  });

  testWidgets('send my CV: the only CV link is picked, message, 1 point; then opens the request', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, en.t('signup.continue')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.send.titleAnon')), findsOneWidget);
    expect((find.text(en.t('m.req.pointsLine', {'n': '3'}))), findsOneWidget);
    expect((find.textContaining('get it back')), findsNothing, reason: 'no promise of a refund');
    expect((find.text('Backend')), findsOneWidget);

    await tester.enterText((find.byType(TextField)), 'Hi, I have 3 years in Spring');
    await tester.tap((find.widgetWithText(FilledButton, en.t('m.req.send'))));
    await tester.pumpAndSettle();

    expect(b.created.single, {'offerId': 1, 'cvId': 11, 'message': 'Hi, I have 3 years in Spring'});
    expect(path(c), '/requests/99');
  });

  testWidgets('send my CV: no CV link yet -> add one on the spot (https only), then send it', (tester) async {
    final b = Backend()..cvs = [];
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, en.t('signup.continue')));
    await tester.pumpAndSettle();

    final send = (find.widgetWithText(FilledButton, en.t('m.req.send')));
    expect((find.text(en.t('err.CV_REQUIRED'))), findsOneWidget);
    expect(tester.widget<FilledButton>(send).onPressed, isNull, reason: 'no CV yet');

    await tester.tap((find.text(en.t('cv.add'))));
    await tester.pumpAndSettle();
    final cvSheet = find.ancestor(of: find.text(en.t('m.cv.sheet.sub')), matching: find.byType(BottomSheet));
    Finder inCvSheet(Finder f) => find.descendant(of: cvSheet, matching: f);
    await tester.enterText(inCvSheet(find.widgetWithText(TextFormField, en.t('cv.label'))), 'Data');
    await tester.enterText(inCvSheet(find.widgetWithText(TextFormField, en.t('cv.url'))), 'http://example.com/cv');
    await tester.tap(inCvSheet(find.widgetWithText(FilledButton, en.t('common.save'))));
    await tester.pumpAndSettle();
    expect(find.text(en.t('err.INVALID_CV_URL')), findsOneWidget, reason: 'checked before sending');
    expect(b.cvs, isEmpty);

    await tester.enterText(inCvSheet(find.widgetWithText(TextFormField, en.t('cv.url'))), 'https://drive.google.com/file/d/data/view');
    await tester.tap(inCvSheet(find.widgetWithText(FilledButton, en.t('common.save'))));
    await tester.pumpAndSettle();
    expect(b.cvs.single['label'], 'Data');
    expect((find.text('Data')), findsOneWidget, reason: 'the new link is picked');

    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(b.created.single['cvId'], 20);
  });

  testWidgets('send my CV: no points left -> explains and blocks', (tester) async {
    final b = Backend()..points = 0;
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, en.t('signup.continue')));
    await tester.pumpAndSettle();
    expect((find.text(en.t('err.NOT_ENOUGH_POINTS'))), findsOneWidget);
    expect(tester.widget<FilledButton>((find.widgetWithText(FilledButton, en.t('m.req.send')))).onPressed, isNull);
  });

  testWidgets('send my CV: points on hold after an interview -> explains, blocks, links to the payment', (tester) async {
    final b = Backend()..lockedBy = 3;
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, en.t('signup.continue')));
    await tester.pumpAndSettle();
    expect((find.text(en.t('m.points.lockedReq'))), findsOneWidget);
    expect(tester.widget<FilledButton>((find.widgetWithText(FilledButton, en.t('m.req.send')))).onPressed, isNull);
    await tester.tap((find.text(en.t('m.points.payNow'))));
    await tester.pumpAndSettle();
    expect(path(c), '/requests/3');
  });

  testWidgets('my requests: Active hides ended requests, All shows everything, tap opens the request', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).go('/candidate/requests');
    await tester.pumpAndSettle();

    expect(find.byType(RequestCard), findsNWidgets(2));
    expect(find.text(en.t('status.REJECTED')), findsNothing);
    expect(find.text(en.t('status.UNDER_REVIEW')), findsOneWidget);
    expect([for (final x in tester.widgetList<LinkChain>(find.byType(LinkChain))) x.done], [1, 2], reason: 'one link per step done');

    await tester.tap(find.byTooltip(en.t('m.req.show')));
    await tester.pumpAndSettle();
    await tester.tap(inSheet(find.text(en.t('req.filterAll'))));
    await tester.pumpAndSettle();
    expect(find.text(en.t('status.REJECTED')), findsOneWidget);

    await tester.tap(find.widgetWithText(RequestCard, 'Engineer 3'));
    await tester.pumpAndSettle();
    expect(path(c), '/requests/3');
  });

  testWidgets('profile: choose my photo (uploaded as PHOTO, saved on the profile)', (tester) async {
    final b = Backend();
    final picker = FakePicker()..next = const PickedFile(name: 'me.jpg', size: 2048, bytes: [255, 216, 255, 0]);
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore(), overrides: [filePickingProvider.overrideWithValue(picker)]);
    c.read(routerProvider).go('/candidate/profile');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sara'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('m.ref.choosePhoto')));
    await tester.pumpAndSettle();

    expect(b.uploads.single.files.single.value.contentType.toString(), 'image/jpeg');
    expect(b.profileUpdates.single, {'photoFileId': 51}, reason: 'only the photo changes');
    expect(find.text(en.t('ref.photoSaved')), findsOneWidget);
  });

  testWidgets('profile: the switch at the top, log out at the bottom; deleting the account is in Settings', (tester) async {
    final b = Backend();
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).go('/candidate/profile');
    await tester.pumpAndSettle();

    expect(find.text(en.t('m.mode.card.seeking')), findsOneWidget);
    expect(find.text(en.t('m.mode.card.referring')), findsOneWidget);
    await tester.dragUntilVisible(find.text(en.t('nav.logout')), find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('nav.logout')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.logout.title')), findsOneWidget, reason: 'asks first');
    await tester.tap(find.text(en.t('common.cancel')));
    await tester.pumpAndSettle();

    c.read(routerProvider).push('/settings');
    await tester.pumpAndSettle();
    final delete = find.text(en.t('m.deleteAccount.action'));
    await tester.scrollUntilVisible(delete, 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text(en.t('m.deleteAccount.title')), findsOneWidget, reason: 'asks first');
  });

  testWidgets('profile: points left, My CVs links (add), job alerts saved on change', (tester) async {
    final b = Backend()..cvs = [];
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).go('/candidate/profile');
    await tester.pumpAndSettle();

    expect(find.text(en.t('m.points.left', {'n': '3'})), findsOneWidget);
    await tester.tap(find.text(en.t('m.profile.myCv')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('cv.title')), findsOneWidget);
    expect(find.text(en.t('m.cv.empty.text')), findsOneWidget);

    await tester.ensureVisible(find.text(en.t('cv.add')));
    await tester.tap(find.text(en.t('cv.add')));
    await tester.pumpAndSettle();
    await tester.enterText(inSheet(find.widgetWithText(TextFormField, en.t('cv.label'))), 'Backend Engineer');
    await tester.enterText(inSheet(find.widgetWithText(TextFormField, en.t('cv.url'))), 'https://drive.google.com/file/d/x/view');
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('common.save'))));
    await tester.pumpAndSettle();
    expect(b.cvs.single, {'id': 20, 'label': 'Backend Engineer', 'url': 'https://drive.google.com/file/d/x/view'});
    expect(find.text('Backend Engineer'), findsOneWidget);
    expect(find.text(en.t('cv.addAnother')), findsOneWidget);

    // let the "saved" message go away first: it covers the bottom of the screen
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('candidate.interests')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('candidate.addInterest')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('tx.profession')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data & AI'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data Engineering'));
    await tester.pumpAndSettle();
    await tester.enterText(inSheet(find.widgetWithText(TextField, en.t('candidate.keyword'))), 'kafka');
    await tester.tap(inSheet(find.widgetWithText(FilledButton, en.t('candidate.addInterest'))));
    await tester.pumpAndSettle();

    expect(b.interests, [
      {'specialization': 'data-engineering', 'keyword': 'kafka'},
    ]);
    expect(find.textContaining('Data Engineering'), findsOneWidget);

    await tester.tap(find.byTooltip(en.t('candidate.remove')));
    await tester.pumpAndSettle();
    expect(b.interests, isEmpty);
  });

  testWidgets('opportunity details: internal / type / mode behind "Job details"; no requests after the deadline', (tester) async {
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

    expect(find.text(en.t('opp.internal')), findsNothing, reason: 'the page starts simple');
    await tester.tap(find.text(en.t('m.job.details')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('opp.internal')), findsOneWidget);
    expect(find.text(en.t('employment.FULL_TIME')), findsOneWidget);
    expect(find.text(en.t('workMode.HYBRID')), findsOneWidget);
    expect(find.text(en.t('opp.deadlinePassed', {'d': en.date(DateTime.parse('2026-11-01'), withTime: false)})), findsOneWidget);
    expect(find.widgetWithText(FilledButton, en.t('signup.continue')), findsNothing, reason: 'DEADLINE_PASSED: no request buttons');
  });

  testWidgets('follow a company: adds a company-only interest, and can be undone', (tester) async {
    final b = Backend()
      ..interests = [
        {'specialization': 'data-engineering'},
      ];
    final c = await pumpApp(tester, adapter: b.adapter, store: signedInStore());
    c.read(routerProvider).push('/opportunities/7');
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.t('m.job.details')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(en.t('opp.followCompany', {'company': 'Acme'})));
    await tester.tap(find.text(en.t('opp.followCompany', {'company': 'Acme'})));
    await tester.pumpAndSettle();
    expect(b.interests, [
      {'specialization': 'data-engineering'},
      {'companyId': 1},
    ]);
    expect(find.text(en.t('opp.followed')), findsOneWidget);

    await tester.tap(find.text(en.t('opp.unfollowCompany', {'company': 'Acme'})));
    await tester.pumpAndSettle();
    expect(b.interests, [
      {'specialization': 'data-engineering'},
    ], reason: 'other interests are kept');
  });
}
