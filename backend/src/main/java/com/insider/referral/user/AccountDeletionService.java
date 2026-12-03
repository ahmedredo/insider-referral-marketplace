package com.insider.referral.user;

import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.AuditService;
import com.insider.referral.file.StorageService;
import com.insider.referral.opportunity.OpportunityService;
import com.insider.referral.opportunity.ReferrerOffer;
import com.insider.referral.opportunity.ReferrerOfferRepository;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.request.ReferralRequestService;
import com.insider.referral.request.ReferralRequestService.Actor;

import jakarta.persistence.EntityManager;

/**
 * Someone deletes their own account (App Store guideline 5.1.1(v): apps that let people sign up must let them
 * delete the account in the app).
 * <ul>
 *   <li>Not while a referral is under way (referred, interview, paid but not completed): money and the other
 *       person depend on it. The app says to finish or close those first ({@code ACTIVE_REFERRALS}).</li>
 *   <li>Open offers are withdrawn and requests not yet referred are cancelled, like when an account is blocked
 *       (points refunded to job seekers, the other side notified).</li>
 *   <li>What identifies the person is erased: email, username (becomes "deleted-ID"), password, Google and Apple
 *       links, LinkedIn, names (become "Deleted user"), photos, nickname, InstaPay details, CV links, job alerts,
 *       notifications, devices and sessions. Apple's tokens are revoked when the app sent a code.</li>
 *   <li>The row stays as DELETED so the other side's past requests, chats and payments still make sense. The email
 *       and LinkedIn are free to sign up again (deleting is not a block).</li>
 * </ul>
 */
@Service
public class AccountDeletionService {
    static final String DELETED_NAME = "Deleted user";

    private final UserRepository users;
    private final RefreshTokenRepository refreshTokens;
    private final CandidateProfileRepository candidates;
    private final ReferrerProfileRepository referrers;
    private final ReferrerOfferRepository offers;
    private final OpportunityService opportunities;
    private final ReferralRequestService requests;
    private final StorageService storage;
    private final AppleTokenRevoker appleRevoker;
    private final AuditService audit;
    private final JdbcTemplate jdbc;
    private final EntityManager em;
    private final Clock clock;

    public AccountDeletionService(UserRepository users, RefreshTokenRepository refreshTokens, CandidateProfileRepository candidates,
                                  ReferrerProfileRepository referrers, ReferrerOfferRepository offers,
                                  OpportunityService opportunities, ReferralRequestService requests, StorageService storage,
                                  AppleTokenRevoker appleRevoker, AuditService audit, JdbcTemplate jdbc, EntityManager em,
                                  Clock clock) {
        this.users = users;
        this.refreshTokens = refreshTokens;
        this.candidates = candidates;
        this.referrers = referrers;
        this.offers = offers;
        this.opportunities = opportunities;
        this.requests = requests;
        this.storage = storage;
        this.appleRevoker = appleRevoker;
        this.audit = audit;
        this.jdbc = jdbc;
        this.em = em;
        this.clock = clock;
    }

    @Transactional
    public void delete(Long userId, String appleAuthorizationCode) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        if (u.getRole() == Role.ADMIN) throw ApiException.forbidden("Admin accounts are removed by another admin");
        if (u.getStatus() == User.Status.DELETED) return;

        Integer underWay = jdbc.queryForObject("""
                SELECT count(*) FROM referral_requests
                WHERE (candidate_id = ? OR referrer_id = ?) AND status IN ('REFERRED', 'INTERVIEW_SCHEDULED', 'PAID')
                """, Integer.class, userId, userId);
        if (underWay != null && underWay > 0) {
            throw new ApiException(HttpStatus.CONFLICT, "ACTIVE_REFERRALS",
                    "Finish or close your referrals in progress (" + underWay + ") before deleting your account");
        }
        boolean hadApple = u.getAppleSub() != null;

        // close what is still open, the same way as for a blocked account
        if (referrers.existsById(userId)) {
            for (ReferrerOffer o : offers.findByReferrerIdAndStatusNotOrderByCreatedAtDesc(userId, ReferrerOffer.Status.DELETED)) {
                opportunities.deleteOffer(Actor.referrer(userId), o.getId());
            }
        }
        if (candidates.existsById(userId)) requests.cancelForDeletedCandidate(userId);
        em.flush();

        // photo files: the stored objects go; the rows stay for references in old chats (nobody can open them)
        List<String> photoKeys = jdbc.queryForList(
                "SELECT storage_key FROM files WHERE owner_id = ? AND purpose = 'PHOTO'", String.class, userId);

        jdbc.update("""
                UPDATE candidate_profiles SET full_name = ?, photo_file_id = NULL WHERE user_id = ?
                """, DELETED_NAME, userId);
        jdbc.update("""
                UPDATE referrer_profiles SET full_name = ?, photo_file_id = NULL, nickname = NULL, nick_photo_file_id = NULL,
                       role_title = NULL, work_email = NULL, work_email_verified = FALSE, instapay_number = NULL,
                       instapay_name = NULL
                WHERE user_id = ?
                """, DELETED_NAME, userId);
        // what the job seeker sent with each request (the referrer saw it); the request itself stays
        jdbc.update("UPDATE referral_requests SET linkedin_url = '', cv_url = NULL, cv_label = NULL WHERE candidate_id = ?", userId);
        jdbc.update("UPDATE verification_requests SET linkedin_url = '' WHERE user_id = ?", userId);
        for (String table : List.of("candidate_cvs", "candidate_interests", "device_tokens", "account_tokens", "notifications")) {
            jdbc.update("DELETE FROM " + table + " WHERE user_id = ?", userId);
        }
        refreshTokens.revokeAllForUser(userId);

        u.setStatus(User.Status.DELETED);
        u.setDeletedAt(Instant.now(clock));
        u.setUsername("deleted-" + userId);
        u.setEmail(null);
        u.setEmailVerified(false);
        u.setPasswordHash(null);
        u.setGoogleSub(null);
        u.setAppleSub(null);
        u.setLinkedinUrl(null);
        u.setLinkedinStatus(User.LinkedinStatus.NOT_ADDED);
        u.setApprovalNote(null);
        users.save(u);

        audit.log(userId, "ACCOUNT_DELETE", "user", userId, Map.of());

        for (String key : photoKeys) {
            try {
                storage.delete(key);
            } catch (RuntimeException e) {
                // the object is unreachable anyway (no profile points to it); a leftover is not worth failing over
            }
        }
        if (hadApple) appleRevoker.revoke(appleAuthorizationCode);
    }
}
