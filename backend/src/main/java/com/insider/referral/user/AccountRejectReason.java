package com.insider.referral.user;

/** Why an admin did not approve an account. The user sees it and can fix their profile, then ask again. */
public enum AccountRejectReason {
    NAME_MISMATCH,          // the name isn't the one on the LinkedIn profile
    COMPANY_MISMATCH,       // the company isn't the one on the LinkedIn profile
    PHOTO_MISMATCH,         // the photo isn't the person on the LinkedIn profile
    LINKEDIN_INVALID,       // the LinkedIn profile can't be found or isn't theirs
    NICKNAME_INAPPROPRIATE,
    NICK_PHOTO_INAPPROPRIATE,
    FAKE_ACCOUNT,
    OTHER;                  // needs a note

    public boolean noteRequired() { return this == OTHER; }
}
