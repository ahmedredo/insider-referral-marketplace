package com.insider.referral.request;

import java.time.Clock;
import java.time.Instant;
import java.util.EnumSet;
import java.util.Optional;
import java.util.Set;

import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.common.ApiException;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.user.Role;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;

/**
 * Spec 9: after COMPLETED or NOT_SELECTED the candidate rates the referrer (public, feeds the track record);
 * optionally the referrer rates the candidate (visible to admins only).
 */
@Service
public class RatingService {
    public record RateBody(@Min(1) @Max(5) int stars, @Size(max = 2000) String comment) {}

    public record RatingDto(Long requestId, int stars, String comment, Instant createdAt) {}

    private static final Set<RequestStatus> RATEABLE = EnumSet.of(RequestStatus.COMPLETED, RequestStatus.NOT_SELECTED);

    private final RatingRepository ratings;
    private final ReferralRequestService requests;
    private final Clock clock;

    public RatingService(RatingRepository ratings, ReferralRequestService requests, Clock clock) {
        this.ratings = ratings;
        this.requests = requests;
        this.clock = clock;
    }

    @Transactional
    public RatingDto rate(Actor actor, Long requestId, RateBody body) {
        ReferralRequest r = requests.getVisible(requestId, actor);
        if (!RATEABLE.contains(r.getStatus())) {
            throw ApiException.conflict("NOT_RATEABLE", "You can rate once the request is completed or not selected");
        }
        if (ratings.findByRequestIdAndFromUser(requestId, actor.userId()).isPresent()) {
            throw ApiException.conflict("ALREADY_RATED", "You already rated this request");
        }
        Rating x = new Rating();
        x.setRequestId(requestId);
        x.setFromUser(actor.userId());
        x.setToUser(actor.type() == ActorType.CANDIDATE ? r.getReferrerId() : r.getCandidateId());
        x.setStars((short) body.stars());
        // Reviews are public: hide contact details the same way as in chat.
        x.setComment(body.comment() == null || body.comment().isBlank() ? null
                : com.insider.referral.chat.ContactMasker.mask(body.comment().trim()));
        x.setCreatedAt(Instant.now(clock));
        ratings.save(x);
        return new RatingDto(requestId, x.getStars(), x.getComment(), x.getCreatedAt());
    }

    public Optional<RatingDto> mine(Actor actor, Long requestId) {
        requests.getVisible(requestId, actor);
        return ratings.findByRequestIdAndFromUser(requestId, actor.userId())
                .map(x -> new RatingDto(requestId, x.getStars(), x.getComment(), x.getCreatedAt()));
    }

    @RestController
    @RequestMapping("/api/v1/requests/{id}/rating")
    static class RatingController {
        private final RatingService service;

        private final RequestActors actors;

        RatingController(RatingService service, RequestActors actors) {
            this.service = service;
            this.actors = actors;
        }

        @PostMapping
        @PreAuthorize("hasAnyRole('CANDIDATE','REFERRER')")
        @ResponseStatus(HttpStatus.CREATED)
        public RatingDto rate(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @Valid @RequestBody RateBody body) {
            return service.rate(actors.forRequest(me, id), id, body);
        }

        @GetMapping
        @PreAuthorize("hasAnyRole('CANDIDATE','REFERRER')")
        public RatingDto mine(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
            return service.mine(actors.forRequest(me, id), id).orElseThrow(() -> ApiException.notFound("Rating"));
        }
    }
}
