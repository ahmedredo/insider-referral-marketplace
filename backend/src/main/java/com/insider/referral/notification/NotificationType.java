package com.insider.referral.notification;

/** Spec 10. Clients render localized text from the type + payload. */
public enum NotificationType {
    NEW_OPPORTUNITY_MATCH,
    NEW_OPPORTUNITY_IN_COMPANY,
    /** The person who posted it withdrew; you now manage the post. */
    OPPORTUNITY_HANDED_OVER,
    NEW_REQUEST,
    REQUEST_STATUS_CHANGED,
    REQUEST_EXPIRING_SOON,
    NEW_CHAT_MESSAGE,
    PAYMENT_DUE,
    PAYMENT_REMINDER,
    PAYMENT_MARKED_PAID,
    PAYMENT_CONFIRMED,
    PAYOUT_SENT,
    COMMISSION_DUE,
    COMMISSION_OVERDUE,
    COMMISSION_CONFIRMED,
    COMMISSION_PROOF_REJECTED,
    INTERVIEW_CONFIRM_NEEDED,
    /** To the referrer: their job seeker reported an interview and can now message them to prepare. */
    INTERVIEW_PREP,
    NEW_PROOF,
    VERIFICATION_APPROVED,
    /** The LinkedIn step of sign-up (on its own, not the referrer's work check). */
    LINKEDIN_VERIFIED,
    LINKEDIN_REJECTED,
    VERIFICATION_REJECTED,
    REPORT_OUTCOME,
    ACCOUNT_APPROVED,
    ACCOUNT_REJECTED,
    ACCOUNT_BLOCKED,
    ACCOUNT_UNBLOCKED,
    /** The other side opened a report on a request you're part of. */
    REPORT_OPENED,
    // ---- to admins: new work waiting (grouped while unread) ----
    ADMIN_ACCOUNT_TO_REVIEW,
    ADMIN_VERIFICATION_TO_REVIEW,
    ADMIN_NEW_REPORT,
    ADMIN_PAYMENT_TO_CONFIRM,
    ADMIN_COMMISSION_TO_CONFIRM,
    /** Someone added a skill that isn't in the list yet. */
    ADMIN_SKILL_TO_REVIEW
}
