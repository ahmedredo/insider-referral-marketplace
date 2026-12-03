package com.insider.dev;

import java.time.Clock;

import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.AuditService;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.company.CompanyRepository;
import com.insider.referral.company.CompanyService;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.settings.SettingsService;
import com.insider.referral.user.BlacklistRepository;
import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;
import com.insider.referral.verification.VerificationRequest;
import com.insider.referral.verification.VerificationRequestRepository;
import com.insider.referral.verification.VerificationService;

/**
 * DEV SERVER ONLY (test classpath, never in the production jar): skips the LinkedIn step for local testing.
 * Starting verification approves it right away, as the seeded admin, through the normal approve path
 * (profile becomes VERIFIED, VERIFICATION_APPROVED notification, audit entry).
 * Turn off with the environment variable DEV_AUTOVERIFY=false to test the real admin flow.
 */
class AutoApproveVerificationService extends VerificationService {
    private final UserRepository users;
    private final String adminUsername;

    AutoApproveVerificationService(VerificationRequestRepository repo, ReferrerProfileRepository referrers,
                                   UserRepository users, CompanyService companyService, CompanyRepository companies,
                                   SettingsService settings, NotificationService notifications, AuditService audit,
                                   RateLimiter rateLimiter, Clock clock, CandidateProfileRepository candidates,
                                   BlacklistRepository blacklist, String adminUsername) {
        super(repo, referrers, users, companyService, companies, settings, notifications, audit, rateLimiter, clock,
                candidates, blacklist);
        this.users = users;
        this.adminUsername = adminUsername;
    }

    @Override
    @Transactional
    public VerificationDto start(Long userId, StartVerification body) {
        VerificationDto started = super.start(userId, body);
        Long adminId = users.findByUsername(adminUsername).map(User::getId).orElse(null);
        approve(adminId, started.id());
        return current(userId);
    }

    /** The LinkedIn-only check (job seekers, or a referrer before the work check): approved right away too. */
    @Override
    @Transactional
    public LinkedinDto startLinkedin(Long userId) {
        LinkedinDto started = super.startLinkedin(userId);
        Long adminId = users.findByUsername(adminUsername).map(User::getId).orElse(null);
        if (started.check() != null && started.check().status() == VerificationRequest.Status.PENDING) approve(adminId, started.check().id());
        return linkedin(userId);
    }
}
