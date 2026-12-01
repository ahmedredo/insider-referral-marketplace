package com.insider.referral.request;

import java.math.BigDecimal;
import java.time.Instant;

import com.insider.referral.profile.PublicReferrerView;
import com.insider.referral.profile.ReferrerProfile;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

public final class RequestDtos {
    private RequestDtos() {}

    /** {@code cvId}: which saved CV link to send; may be left out when the job seeker has exactly one. */
    public record CreateRequest(@NotNull Long offerId, Long cvId, String linkedinUrl, @Size(max = 2000) String message) {}

    public record RejectRequest(@NotNull RejectionReason reason, @Size(max = 2000) String feedback) {}

    public record OpportunitySummary(Long id, String title, String companyName, String roleCategory,
                                     String seniority, String location, String jobLink) {}

    /** Visible to the referrer only (plus admin). */
    /** What the employee sees: the CV link as it was sent with the request. */
    public record CandidateSummary(String fullName, Long photoFileId, String linkedinUrl, String cvLabel, String cvUrl) {}

    /**
     * One shape for both sides. For candidates `referrer` is the public (possibly anonymous) view;
     * for referrers `candidate` carries the CV and LinkedIn of the applicant.
     */
    public record RequestView(Long id, RequestStatus status, boolean disputed, OpportunitySummary opportunity,
                              Long offerId, BigDecimal price, ReferrerProfile.PayoutMode payoutMode, String message,
                              RejectionReason rejectionReason, Instant expiresAt, Instant interviewConfirmDeadline,
                              Instant createdAt, Instant updatedAt,
                              PublicReferrerView referrer, CandidateSummary candidate,
                              /** Which side the viewer is on for this request: CANDIDATE, REFERRER or ADMIN. */
                              ActorType viewerSide) {}

    /** History entries never expose actor ids (would de-anonymize referrers). */
    public record HistoryEntry(RequestStatus fromStatus, RequestStatus toStatus, ActorType actorType,
                               String reasonCode, String reasonText, Instant createdAt) {}

    public record ClearResult(Long offerId, int closedRequests) {}
}
