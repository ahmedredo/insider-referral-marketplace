// Smoke test of the referrer calls (post, dedup + join, incoming, accept / reject / referred / interview,
// offers, profile, commissions) against a running dev backend.
//
//   cd mobile && dart run tool/smoke_referrer.dart [http://localhost:8090]
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:insider_referral/core/api/api.dart';
import 'package:insider_referral/core/api/api_error.dart';
import 'package:insider_referral/core/api/models.dart';

import 'smoke_lib.dart';

// smallest valid PNG (1x1)
final _png = base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

Future<void> main(List<String> args) async {
  final s = Smoke(args);
  final company = 'Smoke Ref Co ${s.stamp}';
  final link = 'https://jobs.example.com/ref-${s.stamp}';

  final a = await s.newVerifiedReferrer(company, 'Backend Lead');
  final b = await s.newVerifiedReferrer(company, 'QA Engineer');

  // post + dedup
  final opp = await a.createOpportunity(
    CreateOpportunity(title: 'Smoke Ref ${s.stamp}', jobLink: link, specialization: 'backend-development', price: 300, capacity: 2),
  );
  s.check(opp.status == OpportunityStatus.open, 'referrer A posts');
  int? existing;
  try {
    await b.createOpportunity(CreateOpportunity(title: 'Same job', jobLink: link, specialization: 'backend-development', capacity: 3));
  } on ApiError catch (e) {
    existing = e.code == 'OPPORTUNITY_EXISTS' ? int.tryParse(RegExp(r'id=(\d+)').firstMatch(e.message ?? '')?[1] ?? '') : null;
  }
  s.check(existing == opp.id, 'same job link -> OPPORTUNITY_EXISTS with the existing id in the message');
  await s.expectCode(
    () => b.createOpportunity(CreateOpportunity(title: 'No link', specialization: 'qa-and-testing', capacity: 1)),
    'JOB_LINK_REQUIRED',
    'a public post without a job link -> JOB_LINK_REQUIRED',
  );
  await b.joinOpportunity(opp.id, price: 250, capacity: 3, capacityMode: CapacityMode.atATime);
  final offersNow = await b.listOffers(opp.id);
  s.check(offersNow.length == 2, 'referrer B joins instead');
  s.check(offersNow.any((o) => o.capacityMode == CapacityMode.atATime), "B's offer counts \"at a time\"");
  await s.expectCode(() => b.joinOpportunity(opp.id, capacity: 1), 'ALREADY_JOINED', 'joining twice -> ALREADY_JOINED');

  final aOffer = (await a.myOffers()).firstWhere((o) => o.opportunity.id == opp.id);

  // candidates request A's offer
  Future<(Api, RequestView)> requester(String name) async {
    final c = await s.newUser(Role.candidate, name);
    final slug = name.replaceAll(' ', '').toLowerCase();
    await c.addCv('Main', 'https://drive.example.com/cv-${s.stamp}-$slug');
    await c.setLinkedin('https://www.linkedin.com/in/smoke-${s.stamp}-$slug');
    return (c, await c.createRequest(CreateRequest(offerId: aOffer.offerId, message: 'Hi')));
  }

  final (c1, r1) = await requester('Smoke C1');
  final (_, r2) = await requester('Smoke C2');

  final toReview = await a.listRequests(status: [RequestStatus.requested, RequestStatus.underReview]);
  s.check(toReview.any((r) => r.id == r1.id) && toReview.any((r) => r.id == r2.id), 'incoming "to review" filter lists both');
  final inProgress = await a.listRequests(status: [RequestStatus.accepted, RequestStatus.referred]);
  s.check(inProgress.every((r) => r.id != r1.id), '"in progress" filter excludes new ones');
  final block = toReview.firstWhere((r) => r.id == r1.id).candidate;
  s.check(block?.cvUrl != null && block?.linkedinUrl != null, 'referrer sees the candidate block with the CV link and LinkedIn');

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
  s.check(mine.othersReferring == 1, 'my offers: one colleague also refers on the post');
  await s.expectCode(() => a.updateOffer(aOffer.offerId, capacity: 0), 'VALIDATION_FAILED', 'capacity 0 is refused');
  final edited = await a.updateOffer(aOffer.offerId, price: 350, capacity: 4);
  s.check(edited.price == 350 && edited.capacity == 4, 'edit price + capacity');
  final (_, r3) = await requester('Smoke C3');
  final cleared = await a.clearOffer(aOffer.offerId);
  s.check(cleared.closedRequests >= 1, 'CLEAR closes the pending request(s)');
  s.check(!cleared.postRemoved && cleared.othersReferring == 1, 'CLEAR keeps the post while B still refers on it');
  s.check((await a.getRequest(r3.id)).status == RequestStatus.closedByReferrer, 'cleared request -> CLOSED_BY_REFERRER');
  s.check((await a.getRequest(r1.id)).status == RequestStatus.interviewScheduled, 'CLEAR leaves requests past referral alone');
  final withdrawn = await b.deleteOffer((await b.myOffers()).firstWhere((o) => o.opportunity.id == opp.id).offerId);
  s.check(withdrawn.postRemoved, 'the last referrer withdrawing removes the post');
  s.check(
    (await b.myOffers()).every((o) => o.opportunity.id != opp.id || o.status == OfferStatus.deleted),
    'delete offer (it leaves "my offers")',
  );
  await s.expectStatus(() => c1.listOffers(opp.id), 404, 'candidates no longer see the removed post');

  // profile
  await s.expectCode(
    () => a.updateReferrerProfile(const UpdateReferrerProfile(payoutMode: PayoutMode.direct)),
    'INSTAPAY_REQUIRED',
    'direct payout without InstaPay -> INSTAPAY_REQUIRED',
  );
  await s.expectCode(
    () => a.updateReferrerProfile(const UpdateReferrerProfile(payoutMode: PayoutMode.direct, instapayNumber: '01011112222')),
    'INSTAPAY_NAME_REQUIRED',
    'direct payout without the InstaPay name -> INSTAPAY_NAME_REQUIRED',
  );
  await s.expectCode(
    () => a.updateReferrerProfile(
      const UpdateReferrerProfile(payoutMode: PayoutMode.direct, instapayNumber: '01011112222', instapayName: 'Ahmed Reda'),
    ),
    'INVALID_INSTAPAY_NAME',
    'a full name instead of the InstaPay form -> INVALID_INSTAPAY_NAME',
  );
  final pub = await a.updateReferrerProfile(
    const UpdateReferrerProfile(
      displayMode: DisplayMode.public,
      payoutMode: PayoutMode.direct,
      instapayNumber: '01011112222',
      instapayName: 'SMOKE R**** T****',
    ),
  );
  s.check(
    pub.displayMode == DisplayMode.public && pub.instapayNumber == '01011112222' && pub.instapayName == 'SMOKE R**** T****',
    'public + direct + InstaPay number and name saved',
  );
  // A's first offer is cleared (no longer listed), so look at a fresh one
  final opp2 = await a.createOpportunity(
    CreateOpportunity(title: 'Smoke Ref 2 ${s.stamp}', specialization: 'qa-and-testing', internal: true, capacity: 1),
  );
  final card = (await c1.listOffers(opp2.id)).single.referrer;
  s.check(!card.anonymous && card.displayName == 'Smoke Referrer', 'public referrer shows the name to candidates');
  await s.expectCode(
    () => a.updateReferrerProfile(const UpdateReferrerProfile(displayMode: DisplayMode.anonymous, nickname: '')),
    'NICKNAME_REQUIRED',
    'anonymous without a nickname -> NICKNAME_REQUIRED',
  );
  final ideas = await a.nicknameSuggestions();
  s.check(ideas.isNotEmpty, 'nickname ideas');
  await a.updateReferrerProfile(UpdateReferrerProfile(displayMode: DisplayMode.anonymous, nickname: ideas.first, showRoleTitle: false));
  final anon = (await c1.listOffers(opp2.id)).single.referrer;
  s.check(
    anon.anonymous && anon.linkedinUrl == null && anon.displayName == ideas.first && anon.roleTitle == null,
    'anonymous: shown by nickname, no name, LinkedIn or (hidden) job title',
  );
  final preview = await a.payoutPreview(price: 300);
  s.check(preview.directNet > 0 && preview.platformNet > 0 && preview.directNet <= 300, 'payout preview');

  // nickname picture: what anonymous job-seeker cards show
  final pic = await a.uploadFile(FilePurpose.photo, MultipartFile.fromBytes(_png, filename: 'cat.png', contentType: DioMediaType.parse('image/png')));
  final withPic = await a.updateReferrerProfile(UpdateReferrerProfile(nickPhotoFileId: pic.id));
  s.check(withPic.nickPhotoFileId == pic.id, 'nickname picture saved');
  s.check((await c1.listOffers(opp2.id)).single.referrer.photoFileId == pic.id, 'anonymous card shows the nickname picture');
  s.check((await c1.fileDownloadUrl(pic.id)).url.isNotEmpty, 'job seekers can open it (signed URL)');

  // payment: the job seeker confirms the interview, pays, the referrer confirms
  s.check((await a.myCommissions()).isEmpty, 'no commissions yet');
  await s.expectStatus(() => c1.getPayment(r1.id), 404, 'no payment before the interview is confirmed');
  s.check((await c1.confirmInterview(r1.id)).interviewConfirmDeadline == null, 'job seeker confirms the interview');
  final due = await c1.getPayment(r1.id);
  s.check(due.status == PaymentStatus.due && due.amount == 300, 'payment due, at the accepted price');
  s.check(due.instructions != null, 'the job seeker gets payment instructions');
  stdout.writeln('      pay to: ${due.mode.wire} ${due.instructions?.payTo != null ? 'number set' : 'no number'}'
      '${due.instructions?.payToName != null ? ', name set' : ''}');
  final seen = await a.getPayment(r1.id);
  s.check(seen.referrerNet != null && seen.referrerNet! < 300, 'the referrer sees the net after commission');
  await a.remindCandidate(r1.id);
  s.check(true, 'referrer can remind');
  final shot = await c1.uploadFile(FilePurpose.proof, MultipartFile.fromBytes(_png, filename: 'pay.png', contentType: DioMediaType.parse('image/png')));
  s.check((await c1.markPaid(r1.id, shot.id)).status == PaymentStatus.markedPaid, 'screenshot sent -> MARKED_PAID');
  if (due.mode == PayoutMode.direct) {
    s.check((await a.confirmPaymentReceived(r1.id)).status == PaymentStatus.confirmed, 'referrer confirms -> CONFIRMED');
    s.check((await a.myCommissions()).isNotEmpty, 'a commission is now due to the platform');
  }

  // notifications
  final inbox = await c1.listNotifications();
  s.check(inbox.isNotEmpty && await c1.unreadCount() > 0, 'the job seeker has unread notifications');
  s.check(inbox.any((n) => n.link?.startsWith('/requests/') ?? false), 'some link to a request');
  await c1.markNotificationRead(inbox.first.id);
  await c1.markAllNotificationsRead();
  s.check(await c1.unreadCount() == 0, 'mark all read -> 0 unread');

  s.done();
}
