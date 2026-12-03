package com.insider.referral.request;

import java.util.EnumSet;
import java.util.Set;

/** Spec 6.2. */
public enum RequestStatus {
    REQUESTED,
    UNDER_REVIEW,
    ACCEPTED,
    REFERRED,
    INTERVIEW_SCHEDULED,
    PAID,
    COMPLETED,
    REJECTED,
    EXPIRED,
    CLOSED_BY_REFERRER,
    OPPORTUNITY_DELETED,
    NOT_SELECTED,
    /** Candidate was blocked by an admin while the request was still pre-referral (no refund). */
    CANCELLED;

    public static final Set<RequestStatus> TERMINAL =
            EnumSet.of(REJECTED, EXPIRED, CLOSED_BY_REFERRER, OPPORTUNITY_DELETED, NOT_SELECTED, COMPLETED, CANCELLED);

    /**
     * Ended for reasons that are not the candidate's fault: the point is refunded (spec 5, 6.1). Not EXPIRED: when the
     * referrer doesn't reply in time the point is spent (points renew every day anyway).
     */
    public static final Set<RequestStatus> NOT_CANDIDATES_FAULT = EnumSet.of(CLOSED_BY_REFERRER, OPPORTUNITY_DELETED);

    /** REQUESTED..ACCEPTED: still closable by CLEAR / delete / expiry. */
    public static final Set<RequestStatus> PRE_REFERRAL = EnumSet.of(REQUESTED, UNDER_REVIEW, ACCEPTED);

    public static final Set<RequestStatus> ACTIVE = EnumSet.complementOf(EnumSet.copyOf(TERMINAL));

    public boolean isTerminal() { return TERMINAL.contains(this); }
}
