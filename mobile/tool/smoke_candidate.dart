// Smoke test of the candidate calls (opportunities, offers, CV, request, interests) against a running dev backend.
//
//   cd mobile && dart run tool/smoke_candidate.dart ../backend/backend.log [http://localhost:8090]
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:insider_referral/core/api/models.dart';
import 'package:insider_referral/core/config.dart';

import 'smoke_lib.dart';

Future<void> main(List<String> args) async {
  final s = Smoke(args, script: 'smoke_candidate.dart');
  final company = 'Smoke Co ${s.stamp}';

  // a verified referrer posts an opportunity
  final ref = await s.newVerifiedReferrer(company, 'Backend Engineer');
  final opp = await ref.createOpportunity(
    CreateOpportunity(
      title: 'Smoke Backend ${s.stamp}',
      jobLink: 'https://jobs.example.com/${s.stamp}',
      roleCategory: 'BACKEND',
      seniority: 'MID',
      location: 'Cairo',
      price: 250,
      capacity: 3,
    ),
  );
  s.check(opp.status == OpportunityStatus.open, 'verified referrer posts an opportunity');

  final cand = await s.newUser(Role.candidate, 'Smoke Candidate');

  // browse + filters
  final hit = await cand.searchOpportunities(q: 'Smoke Backend ${s.stamp}', roleCategory: 'BACKEND');
  s.check(hit.content.any((o) => o.id == opp.id), 'search by title + role finds it');
  final miss = await cand.searchOpportunities(q: 'Smoke Backend ${s.stamp}', seniority: 'SENIOR');
  s.check(miss.content.every((o) => o.id != opp.id), 'level filter excludes it');
  final byCompany = await cand.searchOpportunities(companyId: opp.companyId, size: 5);
  s.check(byCompany.content.any((o) => o.id == opp.id), 'company filter finds it');
  s.check((await cand.searchCompanies(q: 'Smoke Co ${s.stamp}')).any((c) => c.id == opp.companyId), 'company list has the company');
  final page2 = await cand.searchOpportunities(page: 1, size: 1);
  s.check(page2.number == 1, 'paging returns the requested page');

  // detail + offers (anonymous by default)
  s.check((await cand.getOpportunity(opp.id)).title == opp.title, 'opportunity detail');
  final offers = await cand.listOffers(opp.id);
  s.check(offers.length == 1 && offers.single.price == 250 && offers.single.remainingCapacity == 3, 'one offer: price and spots');
  final r = offers.single.referrer;
  s.check(
    !r.anonymous || (r.linkedinUrl == null && r.photoFileId == null && !r.displayName.contains('Smoke Referrer')),
    'anonymous referrer exposes no name, photo or LinkedIn',
  );

  // CV rules
  final points0 = (await cand.getPoints()).balance;
  await s.expectCode(() => cand.createRequest(CreateRequest(offerId: offers.single.offerId)), 'CV_REQUIRED', 'no CV -> CV_REQUIRED');
  await s.expectCode(
    () => cand.uploadFile(FilePurpose.cv, MultipartFile.fromBytes(utf8.encode('not a pdf'), filename: 'cv.pdf')),
    'CV_MUST_BE_PDF',
    'a non-PDF named .pdf is refused (server sniffs the content)',
  );
  final pdf = utf8.encode('%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n');
  final cv = await cand.uploadFile(
    FilePurpose.cv,
    MultipartFile.fromBytes(pdf, filename: 'cv.pdf', contentType: DioMediaType.parse('application/pdf')),
  );
  final profile = await cand.updateCandidateProfile(defaultCvFileId: cv.id);
  s.check(profile.defaultCvFileId == cv.id, 'uploaded CV becomes the default');
  final signed = AppConfig.resolveFileUrl((await cand.fileDownloadUrl(cv.id)).url, s.base);
  final bytes = (await Dio().getUri<List<int>>(signed, options: Options(responseType: ResponseType.bytes))).data!;
  s.check(utf8.decode(bytes.take(5).toList()) == '%PDF-', 'own CV opens through its signed URL (resolved against the API host)');

  // request
  final req = await cand.createRequest(CreateRequest(offerId: offers.single.offerId, message: 'Hi from the smoke test'));
  s.check(req.status == RequestStatus.requested, 'request created as REQUESTED');
  s.check((await cand.getPoints()).balance == points0 - 1, 'it cost one point');
  await s.expectCode(
    () => cand.createRequest(CreateRequest(offerId: offers.single.offerId)),
    'ACTIVE_REQUEST_EXISTS',
    'a second active request -> ACTIVE_REQUEST_EXISTS',
  );
  final mine = await cand.listRequests();
  s.check(mine.any((x) => x.id == req.id && x.status.isActive && x.candidate == null), 'my requests list it (no candidate block for me)');

  // interests
  final saved = await cand.replaceInterests([
    const Interest(roleCategory: 'BACKEND'),
    Interest(companyId: opp.companyId, seniority: 'MID'),
  ]);
  s.check(saved.length == 2, 'interests replaced');
  s.check((await cand.getInterests()).length == 2, 'interests read back');

  s.done();
}
