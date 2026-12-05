package com.insider.referral.profile;

import java.time.Instant;
import java.util.List;

/**
 * The ONLY shape in which a referrer is shown to candidates (spec 3.3, 13).
 * Anonymous referrers: their nickname and nickname picture only (no real name or photo), never the user id.
 * LinkedIn is never shown to job seekers, public or anonymous: it is only for checking the account
 * ({@code linkedinUrl} stays in the shape for older clients and is always null).
 * Built exclusively through {@link #of} so the rule lives in one tested place.
 */
public record PublicReferrerView(
        String displayName,
        boolean anonymous,
        String companyName,
        String roleTitle,
        Long photoFileId,
        String linkedinUrl,
        boolean verifiedProfile,
        boolean verifiedEmployee,
        ReferrerStats stats) {


    public static PublicReferrerView of(ReferrerProfile p, String companyName, String linkedinUrl, ReferrerStats stats) {
        return of(p, companyName, linkedinUrl, stats, false);
    }

    /** [keepAnonymous]: anonymous even when the referrer is public now (a request made while they were anonymous). */
    public static PublicReferrerView of(ReferrerProfile p, String companyName, String linkedinUrl, ReferrerStats stats,
                                        boolean keepAnonymous) {
        boolean anon = keepAnonymous || p.getDisplayMode() == ReferrerProfile.DisplayMode.ANONYMOUS;
        // the job title only if the referrer chose to show it; the company is always shown
        String role = !p.isShowRoleTitle() ? null : p.getRoleTitle() == null ? "Employee" : p.getRoleTitle();
        return new PublicReferrerView(
                anon ? (p.getNickname() != null ? p.getNickname() : "Anonymous " + (role == null ? "referrer" : role)) : p.getFullName(),
                anon,
                companyName,
                role,
                anon ? p.getNickPhotoFileId() : p.getPhotoFileId(),
                null,
                p.isVerified(),
                p.isWorkEmailVerified(),
                stats);
    }
}
