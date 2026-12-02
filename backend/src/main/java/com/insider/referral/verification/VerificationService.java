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
    public record StartVerification(Long companyId, String companyName, String roleTitle, Boolean showRoleTitle) {}

    public record VerificationDto(Long id, VerificationRequest.Status status, String otp, String platformLinkedinUrl,
                                  String linkedinUrl, String companyName, String roleTitle, Instant expiresAt,
                                  boolean expired, String reason, Instant createdAt) {}

    /** What the admin queue shows. */
    public record AdminVerificationDto(Long id, Long userId, String fullName, String email, String otp,
                                       String linkedinUrl, String companyName, String roleTitle,
                                       Instant expiresAt, boolean expired, Instant createdAt,
                                       /** The company was added by this person and isn't approved yet. */
                                       boolean newCompany) {}

    private final VerificationRequestRepository repo;
    private final ReferrerProfileRepository referrers;
    private final UserRepository users;
    private final CompanyService companyService;
    private final CompanyRepository companies;
    private final SettingsService settings;
    private final NotificationService notifications;
    private final AuditService audit;
    private final RateLimiter rateLimiter;
    private final Clock clock;

    public VerificationService(VerificationRequestRepository repo, ReferrerProfileRepository referrers,
                               UserRepository users, CompanyService companyService, CompanyRepository companies,
                               SettingsService settings, NotificationService notifications, AuditService audit,
                               RateLimiter rateLimiter, Clock clock) {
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

    /** Starts (or regenerates) verification. Also used to change company/role: that requires re-verification. */
    @Transactional
    public VerificationDto start(Long userId, StartVerification body) {
        if (body.roleTitle() == null || body.roleTitle().isBlank()) throw ApiException.badRequest("ROLE_REQUIRED", "Role/title is required");
        rateLimiter.check("verify-otp:" + userId, 5, Duration.ofHours(1));
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        ReferrerProfile p = referrers.findById(userId).orElseThrow(() -> ApiException.notFound("Referrer profile"));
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
        notifications.notifyAdmins(NotificationType.ADMIN_VERIFICATION_TO_REVIEW, Map.of("name", p.getFullName(),
                "company", company.getName(), "newCompany", company.getStatus() == Company.Status.PENDING,
                "link", "/admin/verifications"));

        p.setCompanyId(company.getId());
        p.setRoleTitle(v.getRoleTitle());
        p.setVerificationStatus(ReferrerProfile.VerificationStatus.PENDING_VERIFICATION);
        return toDto(v);
    }

    public VerificationDto current(Long userId) {
        return repo.findFirstByUserIdOrderByCreatedAtDesc(userId).map(this::toDto)
                .orElseThrow(() -> ApiException.notFound("Verification request"));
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
        ReferrerProfile p = referrers.findById(v.getUserId()).orElseThrow();
        p.setVerificationStatus(ReferrerProfile.VerificationStatus.VERIFIED);
        // the admin checked the LinkedIn profile shows this company: a newly added company is approved with it
        companies.findById(v.getCompanyId()).filter(c -> c.getStatus() == Company.Status.PENDING)
                .ifPresent(c -> c.setStatus(Company.Status.APPROVED));
        // the admin just checked the LinkedIn profile, name and company: that is the account review too
        users.findById(v.getUserId()).ifPresent(u -> {
            if (u.getApprovalStatus() != com.insider.referral.user.User.Approval.APPROVED) {
                u.setApprovalStatus(com.insider.referral.user.User.Approval.APPROVED);
                u.setApprovalReason(null);
                u.setApprovalNote(null);
                u.setApprovalDecidedAt(Instant.now(clock));
                u.setApprovalDecidedBy(adminId);
            }
        });
        notifications.notify(v.getUserId(), NotificationType.VERIFICATION_APPROVED, Map.of("link", "/referrer/profile"));
        audit.log(adminId, "VERIFICATION_APPROVE", "verification_request", id, Map.of("userId", v.getUserId()));
        return toAdminDto(v);
    }

    @Transactional
    public AdminVerificationDto reject(Long adminId, Long id, String reason) {
        if (reason == null || reason.isBlank()) throw ApiException.badRequest("REASON_REQUIRED", "A reason is required");
        VerificationRequest v = pending(id);
        decide(v, adminId, VerificationRequest.Status.REJECTED, reason.trim());
        ReferrerProfile p = referrers.findById(v.getUserId()).orElseThrow();
        p.setVerificationStatus(ReferrerProfile.VerificationStatus.VERIFICATION_REJECTED);
        notifications.notify(v.getUserId(), NotificationType.VERIFICATION_REJECTED,
                Map.of("reason", reason.trim(), "link", "/referrer/verification"));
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
        return companies.findById(id).map(Company::getName).orElse(null);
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
        String name = referrers.findById(v.getUserId()).map(ReferrerProfile::getFullName).orElse(null);
        return new AdminVerificationDto(v.getId(), v.getUserId(), name, u.getEmail(), v.getOtp(),
                "https://www." + v.getLinkedinUrl(), companyName(v.getCompanyId()), v.getRoleTitle(),
                v.getExpiresAt(), v.getExpiresAt().isBefore(Instant.now(clock)), v.getCreatedAt(),
                companies.findById(v.getCompanyId()).map(c -> c.getStatus() == Company.Status.PENDING).orElse(false));
    }
}
