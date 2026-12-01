package com.insider.referral.profile;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;

import com.insider.referral.common.ApiException;
import com.insider.referral.user.Role;
import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;

/** Preconditions shared by business actions. Enforced server-side, never trusted from the client (spec 13). */
@Component
public class Guards {
    private final UserRepository users;
    private final ReferrerProfileRepository referrers;
    private final CandidateProfileRepository candidates;

    public Guards(UserRepository users, ReferrerProfileRepository referrers, CandidateProfileRepository candidates) {
        this.users = users;
        this.referrers = referrers;
        this.candidates = candidates;
    }

    public User requireActiveUser(Long userId, Role role) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        boolean holds = switch (role) {
            case CANDIDATE -> candidates.existsById(userId);
            case REFERRER -> referrers.existsById(userId);
            case ADMIN -> u.getRole() == Role.ADMIN;
        };
        if (!holds) throw ApiException.forbidden("Only a " + role.name().toLowerCase() + " can do this");
        if (u.getStatus() != User.Status.ACTIVE) throw new ApiException(HttpStatus.FORBIDDEN, "ACCOUNT_BLOCKED", "Account blocked");
        if (u.getApprovalStatus() != User.Approval.APPROVED) {
            throw new ApiException(HttpStatus.FORBIDDEN, "ACCOUNT_NOT_APPROVED", "Your account is waiting for review by our team");
        }
        return u;
    }

    public User requireCandidate(Long userId) { return requireActiveUser(userId, Role.CANDIDATE); }

    /** Referrers can't post or accept until an admin verified them (spec 3.4). */
    public ReferrerProfile requireVerifiedReferrer(Long userId) {
        requireActiveUser(userId, Role.REFERRER);
        ReferrerProfile p = referrers.findById(userId).orElseThrow(() -> ApiException.notFound("Referrer profile"));
        if (!p.isVerified()) throw new ApiException(HttpStatus.FORBIDDEN, "REFERRER_NOT_VERIFIED", "Your profile is not verified yet");
        return p;
    }
}
