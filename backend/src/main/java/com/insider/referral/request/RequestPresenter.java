package com.insider.referral.request;

import java.time.Duration;

import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

import org.springframework.stereotype.Component;

import com.insider.referral.company.Company;
import com.insider.referral.company.CompanyRepository;
import com.insider.referral.opportunity.Opportunity;
import com.insider.referral.opportunity.OpportunityRepository;
import com.insider.referral.profile.CandidateProfile;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.profile.PublicReferrerView;
import com.insider.referral.profile.ReferrerPresenter;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.request.RequestDtos.*;

/** Builds the per-viewer request DTO. Candidates only ever see {@link PublicReferrerView}. */
@Component
public class RequestPresenter {
    private final SettingsService settings;
    private final OpportunityRepository opportunities;
    private final CompanyRepository companies;
    private final CandidateProfileRepository candidates;
    private final ReferrerPresenter referrers;

    private final com.insider.referral.taxonomy.TaxonomyService taxonomy;
    private final ChatWindow chatWindow;
    private final RequestDeadlines deadlines;

    public RequestPresenter(OpportunityRepository opportunities, CompanyRepository companies,
                            CandidateProfileRepository candidates, ReferrerPresenter referrers, com.insider.referral.taxonomy.TaxonomyService taxonomy,
                            ChatWindow chatWindow, RequestDeadlines deadlines, SettingsService settings) {
        this.deadlines = deadlines;
        this.settings = settings;
        this.taxonomy = taxonomy;
        this.chatWindow = chatWindow;
        this.opportunities = opportunities;
        this.companies = companies;
        this.candidates = candidates;
        this.referrers = referrers;
    }

    public RequestView present(ReferralRequest r, Actor viewer) {
        Opportunity o = opportunities.findById(r.getOpportunityId()).orElseThrow();
        String companyName = companies.findById(o.getCompanyId()).map(Company::getName).orElse(null);
        var spec = taxonomy.specialization(o.getSpecializationId());
        OpportunitySummary opp = new OpportunitySummary(o.getId(), o.getTitle(), companyName, spec == null ? null : spec.name(),
                o.getSeniority(), o.getLocation(), o.getJobLink());

        PublicReferrerView referrer = referrers.present(r.getReferrerId(), r.isReferrerAnonymous());
        CandidateSummary candidate = null;
        if (viewer.type() != ActorType.CANDIDATE) {
            CandidateProfile cp = candidates.findById(r.getCandidateId()).orElse(null);
            candidate = new CandidateSummary(cp == null ? null : cp.getFullName(), cp == null ? null : cp.getPhotoFileId(),
                    "https://www." + r.getLinkedinUrl(), r.getCvLabel(), r.getCvUrl());
        }
        // only the job seeker sees (and answers) "Any news from the company?"
        boolean seekerQuestion = viewer.type() == ActorType.CANDIDATE && r.getStatus() == RequestStatus.REFERRED
                && r.getStatusCheckAskedAt() != null;
        return new RequestView(r.getId(), r.getStatus(), r.isDisputed(), opp, r.getOfferId(), r.getPrice(),
                r.getPayoutMode(), r.getMessage(), r.getRejectionReason(), r.getRejectionFeedback(), r.getExpiresAt(),
                r.getStatus() == RequestStatus.INTERVIEW_SCHEDULED && r.getInterviewClaimedAt() != null, r.getCreatedAt(), r.getUpdatedAt(), referrer, candidate, viewer.type(),
                r.getChatStartedAt(), chatWindow.openUntil(r),
                viewer.type() == ActorType.REFERRER && deadlines.askNow(r),
                seekerQuestion, seekerQuestion && !ReferralRequestService.isFree(r)
                        ? r.getStatusCheckAskedAt().plus(Duration.ofHours(settings.getInt(SettingKey.STATUS_CHECK_ANSWER_HOURS))) : null);
    }
}
