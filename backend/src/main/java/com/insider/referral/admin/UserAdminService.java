package com.insider.referral.admin;

import java.time.Clock;
import java.time.Instant;
import java.util.Map;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.AuditService;
import com.insider.referral.company.Company;
import com.insider.referral.company.CompanyRepository;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.opportunity.OpportunityService;
import com.insider.referral.opportunity.ReferrerOffer;
import com.insider.referral.opportunity.ReferrerOfferRepository;
import com.insider.referral.profile.CandidateProfile;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.profile.ReferrerPresenter;
import com.insider.referral.profile.ReferrerProfile;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.profile.ReferrerStats;
import com.insider.referral.request.ReferralRequestService;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.user.BlacklistEntry;
import com.insider.referral.user.BlacklistRepository;
import com.insider.referral.user.RefreshTokenRepository;
import com.insider.referral.user.Role;
import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;

/** Spec 7, 11: user search, block / unblock, blacklist. Every action is audit-logged. */
@Service
public class UserAdminService {
    /** {@code role}: the role used last; {@code roles}: every role held. */
    /**
     * Everything an admin needs to review an account: both names (job seeker / referrer), the nickname, the
     * company, all photos and the LinkedIn link, plus the review status. {@code email} only for Google accounts.
     */
    public record AdminUserDto(Long id, Role role, java.util.List<Role> roles, String fullName, String username, String email,
                               String candidateName, Long candidatePhotoFileId,
                               String referrerName, Long referrerPhotoFileId, String nickname, Long nickPhotoFileId,
                               User.Approval approvalStatus, String approvalReason, String approvalNote, Instant approvalDecidedAt,
                               String linkedinUrl, User.Status status, Instant createdAt, Instant blockedAt,
                               String blockedReason, String companyName, String roleTitle,
                               ReferrerProfile.VerificationStatus verificationStatus,
                               ReferrerProfile.DisplayMode displayMode, ReferrerStats referrerStats,
                               boolean emailVerified, User.LinkedinStatus linkedinStatus) {}

    private final UserRepository users;
    private final BlacklistRepository blacklist;
    private final RefreshTokenRepository refreshTokens;
    private final CandidateProfileRepository candidates;
    private final ReferrerProfileRepository referrers;
    private final CompanyRepository companies;
    private final ReferrerOfferRepository offers;
    private final OpportunityService opportunities;
    private final ReferralRequestService requests;
    private final ReferrerPresenter presenter;
    private final NotificationService notifications;
    private final AuditService audit;
    private final Clock clock;

    public UserAdminService(UserRepository users, BlacklistRepository blacklist, RefreshTokenRepository refreshTokens,
                            CandidateProfileRepository candidates, ReferrerProfileRepository referrers,
                            CompanyRepository companies, ReferrerOfferRepository offers, OpportunityService opportunities,
                            ReferralRequestService requests, ReferrerPresenter presenter,
                            NotificationService notifications, AuditService audit, Clock clock) {
        this.users = users;
        this.blacklist = blacklist;
        this.refreshTokens = refreshTokens;
        this.candidates = candidates;
        this.referrers = referrers;
        this.companies = companies;
        this.offers = offers;
        this.opportunities = opportunities;
        this.requests = requests;
        this.presenter = presenter;
        this.notifications = notifications;
        this.audit = audit;
        this.clock = clock;
    }

    public Page<AdminUserDto> search(String q, Role role, boolean both, User.Status status, User.Approval approval, int page, int size) {
        String query = q == null || q.isBlank() ? null : q.trim();
        return users.search(query, role, both, status, approval, PageRequest.of(page, Math.min(size, 100))).map(u -> toDto(u, false));
    }

    /** The account checks out: name, company, photo and LinkedIn match. */
    @Transactional
    public AdminUserDto approve(Long adminId, Long userId) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        if (u.getRole() == Role.ADMIN) throw ApiException.forbidden("Admins are not reviewed");
        u.setApprovalStatus(User.Approval.APPROVED);
        u.setApprovalReason(null);
        u.setApprovalNote(null);
        u.setApprovalDecidedAt(Instant.now(clock));
        u.setApprovalDecidedBy(adminId);
        notifications.notify(userId, NotificationType.ACCOUNT_APPROVED, approvedNextStep(userId));
        audit.log(adminId, "ACCOUNT_APPROVE", "user", userId, null);
        return toDto(u, true);
    }

    /** Not approved, with a reason the user sees (and an optional note; required for OTHER). They can fix and ask again. */
    @Transactional
    public AdminUserDto reject(Long adminId, Long userId, com.insider.referral.user.AccountRejectReason reason, String note) {
        if (reason == null) throw ApiException.badRequest("REASON_REQUIRED", "Choose a reason");
        String cleanNote = note == null || note.isBlank() ? null : note.trim();
        if (reason.noteRequired() && cleanNote == null) throw ApiException.badRequest("NOTE_REQUIRED", "Explain the reason");
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        if (u.getRole() == Role.ADMIN) throw ApiException.forbidden("Admins are not reviewed");
        u.setApprovalStatus(User.Approval.REJECTED);
        u.setApprovalReason(reason.name());
        u.setApprovalNote(cleanNote);
        u.setApprovalDecidedAt(Instant.now(clock));
        u.setApprovalDecidedBy(adminId);
        notifications.notify(userId, NotificationType.ACCOUNT_REJECTED,
                Map.of("reason", reason.name(), "note", cleanNote == null ? "" : cleanNote, "link", "/"));
        audit.log(adminId, "ACCOUNT_REJECT", "user", userId, Map.of("reason", reason.name(), "note", cleanNote == null ? "" : cleanNote));
        return toDto(u, true);
    }

    /** What the user can do now: job seekers start searching; a referrer still needing the LinkedIn check is sent there. */
    private Map<String, Object> approvedNextStep(Long userId) {
        boolean candidate = candidates.existsById(userId);
        com.insider.referral.profile.ReferrerProfile ref = referrers.findById(userId).orElse(null);
        if (ref != null && !ref.isVerified()) {
            return Map.of("variant", candidate ? "BOTH_VERIFY" : "REFERRER_VERIFY", "link", "/referrer/verification");
        }
        if (ref != null) return Map.of("variant", candidate ? "BOTH" : "REFERRER", "link", candidate ? "/opportunities" : "/referrer/requests");
        return Map.of("variant", "CANDIDATE", "link", "/opportunities");
    }

    public AdminUserDto get(Long userId) {
        return toDto(users.findById(userId).orElseThrow(() -> ApiException.notFound("User")), true);
    }

    /**
     * Block = can't log in (tokens revoked, every request rejected by the auth filter), LinkedIn (and the Google
     * email, if any) blacklisted against re-registration, open offers / requests closed with refunds and notifications.
     */
    @Transactional
    public AdminUserDto block(Long adminId, Long userId, String reason) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        if (u.getRole() == Role.ADMIN) throw ApiException.forbidden("Admins can't be blocked here");
        if (u.getStatus() == User.Status.BLOCKED) return toDto(u, true);
        if (u.getStatus() == User.Status.DELETED) throw ApiException.conflict("ACCOUNT_DELETED", "This account was deleted");
        Instant now = Instant.now(clock);
        u.setStatus(User.Status.BLOCKED);
        u.setBlockedAt(now);
        u.setBlockedReason(reason);

        BlacklistEntry b = new BlacklistEntry();
        b.setUserId(userId);
        b.setEmail(u.getEmail());
        b.setLinkedinUrl(u.getLinkedinUrl());
        b.setReason(reason);
        b.setCreatedAt(now);
        blacklist.save(b);
        refreshTokens.revokeAllForUser(userId);

        int closed = 0;
        if (referrers.existsById(userId)) {
            for (ReferrerOffer o : offers.findByReferrerIdAndStatusNotOrderByCreatedAtDesc(userId, ReferrerOffer.Status.DELETED)) {
                opportunities.deleteOffer(Actor.admin(adminId), o.getId());
                closed++;
            }
        }
        if (candidates.existsById(userId)) {
            closed += requests.cancelForBlockedCandidate(userId, adminId);
        }
        notifications.notify(userId, NotificationType.ACCOUNT_BLOCKED, Map.of("reason", reason == null ? "" : reason));
        audit.log(adminId, "USER_BLOCK", "user", userId, Map.of("reason", reason == null ? "" : reason, "closed", closed));
        return toDto(u, true);
    }

    @Transactional
    public AdminUserDto unblock(Long adminId, Long userId) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        if (u.getStatus() != User.Status.BLOCKED) return toDto(u, true);
        u.setStatus(User.Status.ACTIVE);
        u.setBlockedAt(null);
        u.setBlockedReason(null);
        blacklist.deleteByUserId(userId);
        notifications.notify(userId, NotificationType.ACCOUNT_UNBLOCKED, Map.of("link", "/"));
        audit.log(adminId, "USER_UNBLOCK", "user", userId, null);
        return toDto(u, true);
    }

    private AdminUserDto toDto(User u, boolean withStats) {
        String name = null, company = null, roleTitle = null;
        ReferrerProfile.VerificationStatus vs = null;
        ReferrerProfile.DisplayMode dm = null;
        ReferrerStats stats = null;
        java.util.List<Role> roles = new java.util.ArrayList<>();
        if (u.getRole() == Role.ADMIN) roles.add(Role.ADMIN);
        CandidateProfile cp = candidates.findById(u.getId()).orElse(null);
        if (cp != null) {
            roles.add(Role.CANDIDATE);
            name = cp.getFullName();
        }
        String nickname = null;
        Long refPhoto = null, nickPhoto = null;
        ReferrerProfile p = referrers.findById(u.getId()).orElse(null);
        if (p != null) {
            roles.add(Role.REFERRER);
            name = p.getFullName();
            nickname = p.getNickname();
            refPhoto = p.getPhotoFileId();
            nickPhoto = p.getNickPhotoFileId();
            roleTitle = p.getRoleTitle();
            vs = p.getVerificationStatus();
            dm = p.getDisplayMode();
            company = p.getCompanyId() == null ? null : companies.findById(p.getCompanyId()).map(Company::getName).orElse(null);
            if (withStats) stats = presenter.stats(u.getId());
        }
        ReferrerProfile rp = referrers.findById(u.getId()).orElse(null);
        return new AdminUserDto(u.getId(), u.getRole(), roles, name, u.getUsername(), u.getEmail(),
                cp == null ? null : cp.getFullName(), cp == null ? null : cp.getPhotoFileId(),
                rp == null ? null : rp.getFullName(), refPhoto, nickname, nickPhoto,
                u.getApprovalStatus(), u.getApprovalReason(), u.getApprovalNote(), u.getApprovalDecidedAt(),
                u.getLinkedinUrl(), u.getStatus(), u.getCreatedAt(), u.getBlockedAt(), u.getBlockedReason(), company,
                roleTitle, vs, dm, stats, u.isEmailVerified(), u.getLinkedinStatus());
    }
}
