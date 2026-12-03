package com.insider.referral.verification;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;

import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.AuditService;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.company.Company;
import com.insider.referral.company.CompanyRepository;
import com.insider.referral.company.CompanyService;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.profile.ReferrerProfile;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.security.Hashing;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;
import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;

/**
 * Spec 3.4: referrer gets a 6-digit code, DMs it to the platform's LinkedIn account from their
 * own profile, an admin checks the message came from that profile and approves or rejects.
 */
@Service
public class VerificationService {
    /** {@code companyId}: a company picked from the search; otherwise {@code companyName} (found ignoring case, or added). */
    /** showRoleTitle: whether job seekers will see the job title (optional; the company is always shown). */
    /** linkedinUrl: needed only when the account has no LinkedIn profile yet. */
    public record StartVerification(Long companyId, String companyName, String roleTitle, Boolean showRoleTitle,
                                    String linkedinUrl) {}

    /** The LinkedIn step of sign-up: the profile, its status, and the latest check (with the code while it waits). */
    public record LinkedinDto(String linkedinUrl, User.LinkedinStatus status, VerificationDto check) {}

    public record SetLinkedin(String linkedinUrl) {}

    public record VerificationDto(Long id, VerificationRequest.Status status, String otp, String platformLinkedinUrl,
                                  String linkedinUrl, String companyName, String roleTitle, Instant expiresAt,
                                  boolean expired, String reason, Instant createdAt) {}

    /** What the admin queue shows. */
    public record AdminVerificationDto(Long id, Long userId, String fullName, String username, String email, String otp,
                                       String linkedinUrl, String companyName, String roleTitle,
                                       Instant expiresAt, boolean expired, Instant createdAt,
                                       /** The company was added by this person and isn't approved yet. */
                                       boolean newCompany) {}

    private final VerificationRequestRepository repo;
    private final ReferrerProfileRepository referrers;
    private final com.insider.referral.profile.CandidateProfileRepository candidates;
    private final com.insider.referral.user.BlacklistRepository blacklist;
    private final UserRepository users;
    private final CompanyService companyService;
    private final CompanyRepository companies;
    private final SettingsService settings;
    private final NotificationService notifications;
    private final AuditService audit;
    private final RateLimiter rateLimiter;
    private final Clock clock;
    /** Local-network testing only (VERIFICATION_TEST_AUTO_APPROVE): LinkedIn and work checks approve themselves. */
    private boolean testAutoApprove;
    private String adminUsername = "admin";

    public VerificationService(VerificationRequestRepository repo, ReferrerProfileRepository referrers,
                               UserRepository users, CompanyService companyService, CompanyRepository companies,
                               SettingsService settings, NotificationService notifications, AuditService audit,
                               RateLimiter rateLimiter, Clock clock,
                               com.insider.referral.profile.CandidateProfileRepository candidates,
                               com.insider.referral.user.BlacklistRepository blacklist) {
        this.candidates = candidates;
        this.blacklist = blacklist;
        this.repo = repo;
        this.referrers = referrers;
        this.users = users;
        this.companyService = companyService;
        this.companies = companies;
        this.settings = settings;
        this.notifications = notifications;
        this.audit = audit;
        this.rateLimiter = rateLimiter;
        this.clock = clock;
    }

    /**
     * Test mode for trying the apps on a local network: every LinkedIn and work check is approved the moment it
     * starts, as the seeded admin, through the normal approve path. Never in production (see ProductionSafetyCheck).
     */
    @org.springframework.beans.factory.annotation.Autowired
    void testAutoApprove(@org.springframework.beans.factory.annotation.Value("${app.verification.test-auto-approve:false}") boolean on,
                         @org.springframework.beans.factory.annotation.Value("${app.admin.username:admin}") String adminUsername) {
        this.testAutoApprove = on;
        this.adminUsername = adminUsername;
        if (on) System.out.println("[test] LinkedIn and work checks are AUTO-APPROVED (VERIFICATION_TEST_AUTO_APPROVE)");
    }

    private void autoApproveForTesting(VerificationRequest v) {
        if (!testAutoApprove || v.getStatus() != VerificationRequest.Status.PENDING) return;
        repo.flush();
        approve(users.findByUsername(adminUsername).map(User::getId).orElse(null), v.getId());
    }

    /** Starts (or regenerates) verification. Also used to change company/role: that requires re-verification. */
    @Transactional
    public VerificationDto start(Long userId, StartVerification body) {
        if (body.roleTitle() == null || body.roleTitle().isBlank()) throw ApiException.badRequest("ROLE_REQUIRED", "Role/title is required");
        rateLimiter.check("verify-otp:" + userId, 5, Duration.ofHours(1));
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        ReferrerProfile p = referrers.findById(userId).orElseThrow(() -> ApiException.notFound("Referrer profile"));
        if (body.linkedinUrl() != null && !body.linkedinUrl().isBlank()) changeLinkedin(u, body.linkedinUrl());
        if (u.getLinkedinUrl() == null) throw ApiException.badRequest("LINKEDIN_REQUIRED", "Add your LinkedIn profile first");
        if (body.showRoleTitle() != null) p.setShowRoleTitle(body.showRoleTitle());
        Company company = body.companyId() != null ? companyService.get(body.companyId())
                : companyService.findOrCreate(body.companyName(), userId);

        Instant now = Instant.now(clock);
        for (VerificationRequest old : repo.findByUserIdAndStatus(userId, VerificationRequest.Status.PENDING)) {
            old.setStatus(VerificationRequest.Status.SUPERSEDED);
            old.setDecidedAt(now);
        }
        VerificationRequest v = new VerificationRequest();
        v.setUserId(userId);
        v.setOtp(Hashing.sixDigitCode());
        v.setLinkedinUrl(u.getLinkedinUrl());
        v.setCompanyId(company.getId());
        v.setRoleTitle(body.roleTitle().trim());
        v.setStatus(VerificationRequest.Status.PENDING);
        v.setCreatedAt(now);
        v.setExpiresAt(now.plus(Duration.ofHours(settings.getInt(SettingKey.VERIFICATION_OTP_TTL_HOURS))));
        repo.save(v);
        // the same code proves the LinkedIn profile too
        if (u.getLinkedinStatus() != User.LinkedinStatus.VERIFIED) u.setLinkedinStatus(User.LinkedinStatus.PENDING);
        notifications.notifyAdmins(NotificationType.ADMIN_VERIFICATION_TO_REVIEW, Map.of("name", p.getFullName(),
                "company", company.getName(), "newCompany", company.getStatus() == Company.Status.PENDING,
                "link", "/admin/verifications"));

        p.setCompanyId(company.getId());
        p.setRoleTitle(v.getRoleTitle());
        p.setVerificationStatus(ReferrerProfile.VerificationStatus.PENDING_VERIFICATION);
        autoApproveForTesting(v);
        return toDto(v);
    }

    /** The referrer's latest work check (company + title). */
    public VerificationDto current(Long userId) {
        return repo.findFirstByUserIdAndCompanyIdIsNotNullOrderByCreatedAtDesc(userId).map(this::toDto)
                .orElseThrow(() -> ApiException.notFound("Verification request"));
    }

    // ---- the LinkedIn step of sign-up (any user; independent of the email step)

    public LinkedinDto linkedin(Long userId) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        VerificationDto check = u.getLinkedinUrl() == null ? null
                : repo.findFirstByUserIdOrderByCreatedAtDesc(userId).filter(v -> v.getStatus() != VerificationRequest.Status.SUPERSEDED)
                        .map(this::toDto).orElse(null);
        return new LinkedinDto(u.getLinkedinUrl() == null ? null : "https://www." + u.getLinkedinUrl(), u.getLinkedinStatus(), check);
    }

    /** Add or change the LinkedIn profile. A verified one is locked (ask our team to change it). */
    @Transactional
    public LinkedinDto setLinkedin(Long userId, String url) {
        if (url == null || url.isBlank()) throw ApiException.badRequest("LINKEDIN_REQUIRED", "Enter your LinkedIn profile link");
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        changeLinkedin(u, url);
        return linkedin(userId);
    }

    private void changeLinkedin(User u, String raw) {
        String url = com.insider.referral.user.Normalizers.linkedin(raw);
        if (url.equals(u.getLinkedinUrl())) return;
        if (u.getLinkedinStatus() == User.LinkedinStatus.VERIFIED) {
            throw ApiException.conflict("LINKEDIN_LOCKED", "Your LinkedIn profile is verified; contact us to change it");
        }
        if (blacklist.existsByLinkedinUrl(url)) {
            throw new ApiException(org.springframework.http.HttpStatus.FORBIDDEN, "BLACKLISTED", "This LinkedIn profile is not allowed on the platform");
        }
        if (users.existsByLinkedinUrl(url)) throw ApiException.conflict("LINKEDIN_TAKEN", "LinkedIn profile already registered");
        // a code sent for the old profile no longer proves anything
        Instant now = Instant.now(clock);
        for (VerificationRequest old : repo.findByUserIdAndStatus(u.getId(), VerificationRequest.Status.PENDING)) {
            old.setStatus(VerificationRequest.Status.SUPERSEDED);
            old.setDecidedAt(now);
        }
        referrers.findById(u.getId())
                .filter(p -> p.getVerificationStatus() == ReferrerProfile.VerificationStatus.PENDING_VERIFICATION)
                .ifPresent(p -> p.setVerificationStatus(ReferrerProfile.VerificationStatus.UNVERIFIED));
        u.setLinkedinUrl(url);
        u.setLinkedinStatus(User.LinkedinStatus.UNVERIFIED);
        users.saveAndFlush(u);
    }

    /**
     * Get a code to send from the LinkedIn profile. A referrer's pending work check already carries one
     * (it proves LinkedIn too), so that one is shown instead of a second code.
     */
    @Transactional
    public LinkedinDto startLinkedin(Long userId) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        if (u.getLinkedinUrl() == null) throw ApiException.badRequest("LINKEDIN_REQUIRED", "Add your LinkedIn profile first");
        if (u.getLinkedinStatus() == User.LinkedinStatus.VERIFIED) {
            throw ApiException.conflict("LINKEDIN_ALREADY_VERIFIED", "Your LinkedIn profile is already verified");
        }
        Instant now = Instant.now(clock);
        List<VerificationRequest> pending = repo.findByUserIdAndStatus(userId, VerificationRequest.Status.PENDING);
        boolean workCheckWaiting = pending.stream().anyMatch(v -> v.getCompanyId() != null && v.getExpiresAt().isAfter(now));
        if (workCheckWaiting) return linkedin(userId);

        rateLimiter.check("verify-otp:" + userId, 5, Duration.ofHours(1));
        for (VerificationRequest old : pending) {
            old.setStatus(VerificationRequest.Status.SUPERSEDED);
            old.setDecidedAt(now);
        }
        VerificationRequest v = new VerificationRequest();
        v.setUserId(userId);
        v.setOtp(Hashing.sixDigitCode());
        v.setLinkedinUrl(u.getLinkedinUrl());
        v.setStatus(VerificationRequest.Status.PENDING);
        v.setCreatedAt(now);
        v.setExpiresAt(now.plus(Duration.ofHours(settings.getInt(SettingKey.VERIFICATION_OTP_TTL_HOURS))));
        repo.save(v);
        u.setLinkedinStatus(User.LinkedinStatus.PENDING);
        notifications.notifyAdmins(NotificationType.ADMIN_VERIFICATION_TO_REVIEW, Map.of("name", displayName(userId, u),
                "company", "LinkedIn only", "newCompany", false, "link", "/admin/verifications"));
        autoApproveForTesting(v);
        return linkedin(userId);
    }

    private String displayName(Long userId, User u) {
        return candidates.findById(userId).map(c -> c.getFullName())
                .or(() -> referrers.findById(userId).map(ReferrerProfile::getFullName)).orElse(u.getUsername());
    }

    public List<AdminVerificationDto> queue(int page, int size) {
        return repo.findByStatusOrderByCreatedAtAsc(VerificationRequest.Status.PENDING, PageRequest.of(page, Math.min(size, 100)))
                .stream().map(this::toAdminDto).toList();
    }

    @Transactional
    public AdminVerificationDto approve(Long adminId, Long id) {
        VerificationRequest v = pending(id);
        if (v.getExpiresAt().isBefore(Instant.now(clock))) {
            throw ApiException.conflict("OTP_EXPIRED", "Code expired; the referrer must generate a new one");
        }
        decide(v, adminId, VerificationRequest.Status.APPROVED, null);
        boolean workCheck = v.getCompanyId() != null;
        if (workCheck) {
            ReferrerProfile p = referrers.findById(v.getUserId()).orElseThrow();
            p.setVerificationStatus(ReferrerProfile.VerificationStatus.VERIFIED);
            // the admin checked the LinkedIn profile shows this company: a newly added company is approved with it
            companies.findById(v.getCompanyId()).filter(c -> c.getStatus() == Company.Status.PENDING)
                    .ifPresent(c -> c.setStatus(Company.Status.APPROVED));
        }
        // the admin just checked the LinkedIn profile, name and company: that is the account review too
        users.findById(v.getUserId()).ifPresent(u -> {
            // the code came from this profile: the LinkedIn step is done (whatever the email step's status)
            if (v.getLinkedinUrl().equals(u.getLinkedinUrl())) u.setLinkedinStatus(User.LinkedinStatus.VERIFIED);
            if (u.getApprovalStatus() != com.insider.referral.user.User.Approval.APPROVED) {
                u.setApprovalStatus(com.insider.referral.user.User.Approval.APPROVED);
                u.setApprovalReason(null);
                u.setApprovalNote(null);
                u.setApprovalDecidedAt(Instant.now(clock));
                u.setApprovalDecidedBy(adminId);
            }
        });
        if (workCheck) notifications.notify(v.getUserId(), NotificationType.VERIFICATION_APPROVED, Map.of("link", "/referrer/profile"));
        else notifications.notify(v.getUserId(), NotificationType.LINKEDIN_VERIFIED, Map.of("link", "/account"));
        audit.log(adminId, "VERIFICATION_APPROVE", "verification_request", id, Map.of("userId", v.getUserId()));
        return toAdminDto(v);
    }

    @Transactional
    public AdminVerificationDto reject(Long adminId, Long id, String reason) {
        if (reason == null || reason.isBlank()) throw ApiException.badRequest("REASON_REQUIRED", "A reason is required");
        VerificationRequest v = pending(id);
        decide(v, adminId, VerificationRequest.Status.REJECTED, reason.trim());
        users.findById(v.getUserId())
                .filter(u -> u.getLinkedinStatus() != User.LinkedinStatus.VERIFIED && v.getLinkedinUrl().equals(u.getLinkedinUrl()))
                .ifPresent(u -> u.setLinkedinStatus(User.LinkedinStatus.REJECTED));
        if (v.getCompanyId() != null) {
            ReferrerProfile p = referrers.findById(v.getUserId()).orElseThrow();
            p.setVerificationStatus(ReferrerProfile.VerificationStatus.VERIFICATION_REJECTED);
            notifications.notify(v.getUserId(), NotificationType.VERIFICATION_REJECTED,
                    Map.of("reason", reason.trim(), "link", "/referrer/verification"));
        } else {
            notifications.notify(v.getUserId(), NotificationType.LINKEDIN_REJECTED, Map.of("reason", reason.trim(), "link", "/account"));
        }
        audit.log(adminId, "VERIFICATION_REJECT", "verification_request", id, Map.of("userId", v.getUserId(), "reason", reason));
        return toAdminDto(v);
    }

    private VerificationRequest pending(Long id) {
        VerificationRequest v = repo.findById(id).orElseThrow(() -> ApiException.notFound("Verification request"));
        if (v.getStatus() != VerificationRequest.Status.PENDING) throw ApiException.conflict("ALREADY_DECIDED", "Already decided");
        return v;
    }

    private void decide(VerificationRequest v, Long adminId, VerificationRequest.Status status, String reason) {
        v.setStatus(status);
        v.setAdminId(adminId);
        v.setReason(reason);
        v.setDecidedAt(Instant.now(clock));
    }

    private String companyName(Long id) {
        return id == null ? null : companies.findById(id).map(Company::getName).orElse(null);
    }

    private VerificationDto toDto(VerificationRequest v) {
        boolean expired = v.getExpiresAt().isBefore(Instant.now(clock));
        return new VerificationDto(v.getId(), v.getStatus(),
                v.getStatus() == VerificationRequest.Status.PENDING ? v.getOtp() : null,
                settings.get(SettingKey.PLATFORM_LINKEDIN_URL), v.getLinkedinUrl(), companyName(v.getCompanyId()),
                v.getRoleTitle(), v.getExpiresAt(), expired, v.getReason(), v.getCreatedAt());
    }

    private AdminVerificationDto toAdminDto(VerificationRequest v) {
        User u = users.findById(v.getUserId()).orElseThrow();
        String name = displayName(v.getUserId(), u);
        return new AdminVerificationDto(v.getId(), v.getUserId(), name, u.getUsername(), u.getEmail(), v.getOtp(),
                "https://www." + v.getLinkedinUrl(), companyName(v.getCompanyId()), v.getRoleTitle(),
                v.getExpiresAt(), v.getExpiresAt().isBefore(Instant.now(clock)), v.getCreatedAt(),
                v.getCompanyId() != null && companies.findById(v.getCompanyId()).map(c -> c.getStatus() == Company.Status.PENDING).orElse(false));
    }
}
