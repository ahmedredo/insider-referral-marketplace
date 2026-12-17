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

    /** specialization: its display name, e.g. "Civil Engineering". */
    public record OpportunitySummary(Long id, String title, String companyName, String specialization,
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
                              RejectionReason rejectionReason,
                              /** The referrer's written feedback on a rejection, if any. */
                              String rejectionFeedback,
                              Instant expiresAt,
                              /** The referrer reported an interview and the job seeker hasn't confirmed it or said no yet. */
                              boolean awaitingInterviewConfirm,
                              Instant createdAt, Instant updatedAt,
                              PublicReferrerView referrer, CandidateSummary candidate,
                              /** Which side the viewer is on for this request: CANDIDATE, REFERRER or ADMIN. */
                              ActorType viewerSide,
                              /** When the referrer wrote first in the chat; the job seeker can reply from then on. */
                              Instant chatStartedAt,
                              /** A completed request's chat stays open until then (null: it follows the status). */
                              Instant chatOpenUntil,
                              /** For the referrer: ask now "Still planning to refer?" (more time). */
                              boolean askToExtend,
                              /** For the job seeker: "Any news from the company?" is waiting for their answer. */
                              boolean statusCheck,
                              /** When that unanswered question starts stopping new requests (paid referrals; null if never). */
                              Instant statusCheckLocksAt) {}

    /** History entries never expose actor ids (would de-anonymize referrers). */
    public record HistoryEntry(RequestStatus fromStatus, RequestStatus toStatus, ActorType actorType,
                               String reasonCode, String reasonText, Instant createdAt) {}

    /** postRemoved: you were the last one referring on the post. */
    public record ClearResult(Long offerId, int closedRequests, boolean postRemoved, int othersReferring) {
        public ClearResult(Long offerId, int closedRequests) { this(offerId, closedRequests, false, 0); }
    }
}
