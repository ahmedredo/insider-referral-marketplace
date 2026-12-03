// Smoke test of the candidate calls (taxonomy, skills, opportunities, offers, CV links, request, alerts)
// against a running dev backend.
//
//   cd mobile && dart run tool/smoke_candidate.dart [http://localhost:8090]
import 'package:insider_referral/core/api/models.dart';

import 'smoke_lib.dart';

Future<void> main(List<String> args) async {
  final s = Smoke(args);
  final company = 'Smoke Co ${s.stamp}';

  // taxonomy + skills
  final tax = await s.anon.taxonomy();
  s.check(tax.fieldOf('backend-development')?.code == 'software-and-it', 'taxonomy: backend-development is under Software & IT');
  s.check(tax.industryName('telecommunications') != null && tax.seniorities.isNotEmpty, 'taxonomy has industries and levels');
  final skills = await s.anon.suggestSkills(q: 'jav');
  s.check(skills.any((k) => k.name.toLowerCase() == 'java'), 'skill suggestions find Java');
  s.check((await s.anon.checkSkill('Senior Backend Engineer')).looksLikeTitle, 'a job title typed as a skill is flagged');

  // a verified referrer posts an opportunity
  final ref = await s.newVerifiedReferrer(company, 'Backend Engineer');
  final opp = await ref.createOpportunity(
    CreateOpportunity(
      title: 'Smoke Backend ${s.stamp}',
      jobLink: 'https://jobs.example.com/${s.stamp}',
      specialization: 'backend-development',
      industry: 'telecommunications',
      skills: const ['Java', 'Spring Boot'],
      seniority: 'MID',
      location: 'Cairo',
      price: 250,
      capacity: 3,
    ),
  );
  s.check(opp.status == OpportunityStatus.open, 'verified referrer posts an opportunity');
  s.check(
    opp.field?.code == 'software-and-it' && opp.specialization?.code == 'backend-development' && opp.skills.length == 2,
    'the post carries its field, specialization and skills',
  );

  final cand = await s.newUser(Role.candidate, 'Smoke Candidate');

  // browse + filters
  final hit = await cand.searchOpportunities(q: 'Smoke Backend ${s.stamp}', specialization: 'backend-development');
  s.check(hit.content.any((o) => o.id == opp.id), 'search by title + specialization finds it');
  final byField = await cand.searchOpportunities(q: 'Smoke Backend ${s.stamp}', field: 'software-and-it', industry: 'telecommunications');
  s.check(byField.content.any((o) => o.id == opp.id), 'field + industry filters find it');
  final bySkill = await cand.searchOpportunities(q: 'Smoke Backend ${s.stamp}', skill: 'java');
  s.check(bySkill.content.any((o) => o.id == opp.id), 'skill filter finds it');
  final otherField = await cand.searchOpportunities(q: 'Smoke Backend ${s.stamp}', specialization: 'frontend-development');
  s.check(otherField.content.every((o) => o.id != opp.id), 'another specialization excludes it');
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

  // CV links
  final points0 = (await cand.getPoints()).balance;
  await s.expectCode(() => cand.createRequest(CreateRequest(offerId: offers.single.offerId)), 'CV_REQUIRED', 'no CV -> CV_REQUIRED');
  final cv = await cand.addCv('Backend', 'https://drive.example.com/cv-${s.stamp}');
  s.check((await cand.listCvs()).any((c) => c.id == cv.id), 'CV link saved');

  // request
  await s.expectCode(
    () => cand.createRequest(CreateRequest(offerId: offers.single.offerId)),
    'LINKEDIN_REQUIRED',
    'no LinkedIn on the account -> LINKEDIN_REQUIRED',
  );
  await cand.setLinkedin('https://www.linkedin.com/in/smoke-cand-${s.stamp}');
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
    const Interest(specialization: 'backend-development', industry: 'telecommunications'),
    Interest(companyId: opp.companyId),
    const Interest(keyword: 'kotlin'),
  ]);
  s.check(saved.length == 3, 'job alerts replaced');
  final back = await cand.getInterests();
  s.check(back.length == 3 && back.any((i) => i.companyOnly), 'job alerts read back (one is "follow this company")');

  s.done();
}
