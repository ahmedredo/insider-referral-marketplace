package com.insider.referral.request;

import java.math.BigDecimal;
import java.time.Instant;

import com.insider.referral.profile.ReferrerProfile;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

@Entity
@Table(name = "referral_requests")
@Getter @Setter @NoArgsConstructor
public class ReferralRequest {
    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private Long offerId;
    private Long opportunityId;
    private Long candidateId;
    private Long referrerId;
    /** The CV link sent with this request (a copy: later edits to the profile don't change it). */
    private String cvLabel;
    private String cvUrl;
    private String linkedinUrl;
    private String message;

    @Enumerated(EnumType.STRING)
    private RequestStatus status;

    private boolean disputed;
    private BigDecimal price;

    /** Locked when the request is accepted (spec 8). */
    @Enumerated(EnumType.STRING)
    private ReferrerProfile.PayoutMode payoutMode;

    private int pointsCharged;
    private boolean pointsRefunded;

    @Enumerated(EnumType.STRING)
    private RejectionReason rejectionReason;
    /** The referrer's note on a rejection (contact details masked), shown to the job seeker. */
    private String rejectionFeedback;
    /** The referrer was anonymous when this request was made: it stays anonymous even if they go public later. */
    private boolean referrerAnonymous;

    private Instant expiresAt;
    /**
     * When the referrer (not the job seeker) reported the interview. While set, the job seeker must confirm it or say
     * it didn't happen; there is no time limit, and their points stay on hold until they answer.
     */
    @Column(name = "interview_confirm_deadline")
    private Instant interviewClaimedAt;
    /** The referrer's interview report was last brought up again to the job seeker (every 2 days until they answer). */
    private Instant interviewRemindedAt;
    /** Referred: when the job seeker is next asked "Any news from the company?" (null while a question is open). */
    private Instant statusCheckNextAt;
    /** Referred: when the open "Any news?" question was sent; null when there is none. */
    private Instant statusCheckAskedAt;
    /** The open question's reminder went out (once, a day after it). */
    private boolean statusCheckReminded;
    /** When the referrer sent the first chat message; until then the job seeker can read the chat but not write. */
    private Instant chatStartedAt;
    private Instant createdAt;
    private Instant updatedAt;

    @Version
    private long version;
}
