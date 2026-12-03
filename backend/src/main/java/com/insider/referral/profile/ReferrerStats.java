package com.insider.referral.profile;

/** Track record, e.g. "35 referrals · 22 reached interview" (spec 4.3). */
public record ReferrerStats(
        long requestsAccepted,
        long referralsSent,
        long reachedInterview,
        Double interviewRate,
        long expiredWithoutAction,
        Long avgResponseMinutes) {

    public static final ReferrerStats EMPTY = new ReferrerStats(0, 0, 0, null, 0, null);
}
