package com.insider.referral.profile;

import org.springframework.stereotype.Component;

import com.insider.referral.company.CompanyRepository;
import com.insider.referral.request.ReferralRequestRepository;

/** Builds {@link PublicReferrerView}s with live stats. */
@Component
public class ReferrerPresenter {
    private final ReferrerProfileRepository profiles;
    private final CompanyRepository companies;
    private final ReferralRequestRepository requests;

    public ReferrerPresenter(ReferrerProfileRepository profiles, CompanyRepository companies,
                             ReferralRequestRepository requests) {
        this.profiles = profiles;
        this.companies = companies;
        this.requests = requests;
    }

    public PublicReferrerView present(Long referrerId) {
        return present(referrerId, false);
    }

    /** [keepAnonymous]: shown anonymously even if the referrer is public now (a request made while they were anonymous). */
    public PublicReferrerView present(Long referrerId, boolean keepAnonymous) {
        ReferrerProfile p = profiles.findById(referrerId).orElseThrow();
        String company = p.getCompanyId() == null ? null
                : companies.findById(p.getCompanyId()).map(c -> c.getName()).orElse(null);
        // LinkedIn is for checking the account only: never passed to job seekers
        return PublicReferrerView.of(p, company, null, stats(referrerId), keepAnonymous);
    }

    public ReferrerStats stats(Long referrerId) {
        var row = requests.referrerStats(referrerId);
        if (row == null) return ReferrerStats.EMPTY;
        Double rate = row.getReferred() == 0 ? null : (double) row.getInterviews() / row.getReferred();
        Long respMin = row.getAvgResponseSeconds() == null ? null : Math.round(row.getAvgResponseSeconds() / 60);
        return new ReferrerStats(row.getAccepted(), row.getReferred(), row.getInterviews(), rate,
                row.getExpiredByReferrer(), respMin);
    }
}
