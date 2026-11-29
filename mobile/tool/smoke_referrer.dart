// Smoke test of the referrer calls (post, dedup + join, incoming, accept / reject / referred / interview,
// offers, profile, commissions) against a running dev backend.
//
//   cd mobile && dart run tool/smoke_referrer.dart ../backend/backend.log [http://localhost:8090]
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:insider_referral/core/api/api.dart';
import 'package:insider_referral/core/api/api_error.dart';
import 'package:insider_referral/core/api/models.dart';

import 'smoke_lib.dart';

final _pdf = utf8.encode('%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n');
// smallest valid PNG (1x1)
final _png = base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

Future<void> main(List<String> args) async {
  final s = Smoke(args, script: 'smoke_referrer.dart');
  final company = 'Smoke Ref Co ${s.stamp}';
  final link = 'https://jobs.example.com/ref-${s.stamp}';

  final a = await s.newVerifiedReferrer(company, 'Backend Lead');
  final b = await s.newVerifiedReferrer(company, 'QA Engineer');

  // post + dedup
  final opp = await a.createOpportunity(
    CreateOpportunity(title: 'Smoke Ref ${s.stamp}', jobLink: link, roleCategory: 'BACKEND', price: 300, capacity: 2),
  );
  s.check(opp.status == OpportunityStatus.open, 'referrer A posts');
  int? existing;
  try {
    await b.createOpportunity(CreateOpportunity(title: 'Same job', jobLink: link, roleCategory: 'BACKEND', capacity: 3));
  } on ApiError catch (e) {
    existing = e.code == 'OPPORTUNITY_EXISTS' ? int.tryParse(RegExp(r'id=(\d+)').firstMatch(e.message ?? '')?[1] ?? '') : null;
  }
  s.check(existing == opp.id, 'same job link -> OPPORTUNITY_EXISTS with the existing id in the message');
  await b.joinOpportunity(opp.id, price: 250, capacity: 3);
  s.check((await b.listOffers(opp.id)).length == 2, 'referrer B joins instead');
  await s.expectCode(() => b.joinOpportunity(opp.id, capacity: 1), 'ALREADY_JOINED', 'joining twice -> ALREADY_JOINED');

  final aOffer = (await a.myOffers()).firstWhere((o) => o.opportunity.id == opp.id);

  // candidates request A's offer
  Future<(Api, RequestView)> requester(String name) async {
    final c = await s.newUser(Role.candidate, name);
    final cv = await c.uploadFile(
      FilePurpose.cv,
      MultipartFile.fromBytes(_pdf, filename: 'cv.pdf', contentType: DioMediaType.parse('application/pdf')),
    );
    await c.updateCandidateProfile(defaultCvFileId: cv.id);
    return (c, await c.createRequest(CreateRequest(offerId: aOffer.offerId, message: 'Hi')));
  }

  final (c1, r1) = await requester('Smoke C1');
  final (_, r2) = await requester('Smoke C2');

  final toReview = await a.listRequests(status: [RequestStatus.requested, RequestStatus.underReview]);
  s.check(toReview.any((r) => r.id == r1.id) && toReview.any((r) => r.id == r2.id), 'incoming "to review" filter lists both');
  final inProgress = await a.listRequests(status: [RequestStatus.accepted, RequestStatus.referred]);
  s.check(inProgress.every((r) => r.id != r1.id), '"in progress" filter excludes new ones');
  s.check(toReview.firstWhere((r) => r.id == r1.id).candidate?.cvFileId != null, 'referrer sees the candidate block with the CV');
  s.check((await a.fileDownloadUrl(toReview.first.candidate!.cvFileId!)).url.isNotEmpty, 'referrer can open the candidate CV');

  s.check((await a.openRequest(r1.id)).status == RequestStatus.underReview, 'opening -> UNDER_REVIEW');
  s.check((await c1.getRequest(r1.id)).status == RequestStatus.underReview, 'candidate sees UNDER_REVIEW');

  // reject needs feedback for CV_NEEDS_IMPROVEMENT
  await s.expectCode(
    () => a.rejectRequest(r2.id, RejectionReason.cvNeedsImprovement),
    'FEEDBACK_REQUIRED',
    'reject without feedback -> FEEDBACK_REQUIRED',
  );
  final rejected = await a.rejectRequest(r2.id, RejectionReason.cvNeedsImprovement, feedback: 'Add measurable results');
  s.check(
    rejected.status == RequestStatus.rejected && rejected.rejectionReason == RejectionReason.cvNeedsImprovement,
    'reject with feedback',
  );
  s.check((await a.requestHistory(r2.id)).any((h) => h.reasonText == 'Add measurable results'), 'feedback is on the timeline');

  // accept -> referred (with proof) -> interview
  final accepted = await a.acceptRequest(r1.id);
  s.check(accepted.status == RequestStatus.accepted && accepted.payoutMode != null, 'accept locks the payout mode');
  final proof = await a.uploadFile(
    FilePurpose.proof,
    MultipartFile.fromBytes(_png, filename: 'p.png', contentType: DioMediaType.parse('image/png')),
  );
  final referred = await a.markReferred(r1.id, proofFileId: proof.id);
  s.check(referred.status == RequestStatus.referred, 'sent to HR with a proof photo');
  s.check(
    (await a.listProofs(r1.id)).any((p) => p.type == ProofType.referral && p.fileId == proof.id),
    'the proof is attached as REFERRAL',
  );
  final interview = await a.markInterview(r1.id);
  s.check(
    interview.status == RequestStatus.interviewScheduled && interview.interviewConfirmDeadline != null,
    'referrer reports the interview -> INTERVIEW_SCHEDULED, waiting for the candidate (deadline set)',
  );

  // offers
  final mine = (await a.myOffers()).firstWhere((o) => o.offerId == aOffer.offerId);
  s.check(mine.acceptedCount == 1 && mine.capacity == 2, 'my offers: 1 / 2 accepted');
  await s.expectCode(() => a.updateOffer(aOffer.offerId, capacity: 0), 'VALIDATION_FAILED', 'capacity 0 is refused');
  final edited = await a.updateOffer(aOffer.offerId, price: 350, capacity: 4);
  s.check(edited.price == 350 && edited.capacity == 4, 'edit price + capacity');
  final (_, r3) = await requester('Smoke C3');
  final cleared = await a.clearOffer(aOffer.offerId);
  s.check(cleared.closedRequests >= 1, 'CLEAR closes the pending request(s)');
  s.check((await a.getRequest(r3.id)).status == RequestStatus.closedByReferrer, 'cleared request -> CLOSED_BY_REFERRER');
  s.check((await a.getRequest(r1.id)).status == RequestStatus.interviewScheduled, 'CLEAR leaves requests past referral alone');
  await b.deleteOffer((await b.myOffers()).firstWhere((o) => o.opportunity.id == opp.id).offerId);
  s.check(
    (await b.myOffers()).every((o) => o.opportunity.id != opp.id || o.status == OfferStatus.deleted),
    'delete offer (it leaves "my offers")',
  );
  s.check((await c1.listOffers(opp.id)).every((o) => o.referrer.roleTitle != 'QA Engineer'), 'candidates no longer see the deleted offer');

  // profile
  await s.expectCode(
    () => a.updateReferrerProfile(const UpdateReferrerProfile(payoutMode: PayoutMode.direct)),
    'INSTAPAY_REQUIRED',
    'direct payout without InstaPay -> INSTAPAY_REQUIRED',
  );
  final pub = await a.updateReferrerProfile(
    const UpdateReferrerProfile(displayMode: DisplayMode.public, payoutMode: PayoutMode.direct, instapayNumber: '01011112222'),
  );
  s.check(pub.displayMode == DisplayMode.public && pub.instapayNumber == '01011112222', 'public + direct + InstaPay saved');
  // A's first offer is cleared (no longer listed), so look at a fresh one
  final opp2 = await a.createOpportunity(CreateOpportunity(title: 'Smoke Ref 2 ${s.stamp}', roleCategory: 'QA', capacity: 1));
  final card = (await c1.listOffers(opp2.id)).single.referrer;
  s.check(!card.anonymous && card.displayName == 'Smoke Referrer', 'public referrer shows the name to candidates');
  await a.updateReferrerProfile(const UpdateReferrerProfile(displayMode: DisplayMode.anonymous));
  final anon = (await c1.listOffers(opp2.id)).single.referrer;
  s.check(
    anon.anonymous && anon.linkedinUrl == null && !anon.displayName.contains('Smoke Referrer'),
    'back to anonymous: no name or LinkedIn',
  );
  final preview = await a.payoutPreview(price: 300);
  s.check(preview.directNet > 0 && preview.platformNet > 0 && preview.directNet <= 300, 'payout preview');

  // commissions (none yet)
  s.check((await a.myCommissions()).isEmpty, 'no commissions yet');

  s.done();
}
