package com.insider.referral.request;

import org.springframework.stereotype.Component;

import com.insider.referral.common.ApiException;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.user.Role;

/**
 * Which side the caller is on. A person can hold both roles, so the side comes from the request itself
 * (did they make it or receive it?), not from a mode they picked. They can never be both on one request,
 * because requesting a referral from your own offer is refused.
 */
@Component
public class RequestActors {
    private final ReferralRequestRepository requests;

    public RequestActors(ReferralRequestRepository requests) { this.requests = requests; }

    /** For anything about one request. Outsiders get 404, as before. */
    public Actor forRequest(AuthPrincipal p, Long requestId) {
        if (p.isAdmin()) return Actor.admin(p.id());
        ReferralRequest r = requests.findById(requestId).orElseThrow(() -> ApiException.notFound("Request"));
        if (r.getCandidateId().equals(p.id()) && p.has(Role.CANDIDATE)) return Actor.candidate(p.id());
        if (r.getReferrerId().equals(p.id()) && p.has(Role.REFERRER)) return Actor.referrer(p.id());
        throw ApiException.notFound("Request");
    }

    /** For lists: the side asked for ({@code as}), else the caller's default role. Must be a role they hold. */
    public Actor forSide(AuthPrincipal p, Role as) {
        Role side = as != null ? as : p.role();
        if (!p.has(side)) throw ApiException.forbidden("You don't have the " + side.name().toLowerCase() + " role");
        return switch (side) {
            case CANDIDATE -> Actor.candidate(p.id());
            case REFERRER -> Actor.referrer(p.id());
            case ADMIN -> Actor.admin(p.id());
        };
    }
}
