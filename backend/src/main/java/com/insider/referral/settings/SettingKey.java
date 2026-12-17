package com.insider.referral.settings;

/**
 * Every [CONFIG] value from the spec. Defaults live here; admins override them
 * at runtime through /admin/settings (stored in the settings table).
 */
public enum SettingKey {
    PROOF_MAX_BYTES("proof.maxBytes", "10485760"),
    PLATFORM_LINKEDIN_URL("verification.platformLinkedinUrl", "https://www.linkedin.com/company/insider-referral"),
    VERIFICATION_OTP_TTL_HOURS("verification.otpTtlHours", "48"),
    DEFAULT_OFFER_PRICE("offer.defaultPrice", "200"),
    /** The highest consultation fee a referrer can ask (EGP). 0 (free) is always allowed. */
    MAX_OFFER_PRICE("offer.maxPrice", "100000"),
    DAILY_POINTS("points.daily", "10"),
    REQUEST_POINT_COST("points.requestCost", "1"),
    REQUEST_RESPONSE_HOURS("request.responseTimeoutHours", "72"),
    /** Accepted and not referred yet for this long: the request closes (the referrer can add this much again). */
    ACCEPTED_TIMEOUT_DAYS("request.acceptedTimeoutDays", "21"),
    /** The most an accepted request can wait to be referred, counted from the accept, with every extension. */
    ACCEPTED_MAX_DAYS("request.acceptedMaxDays", "60"),
    /** Referred to HR and no interview reported for this long: the request closes as "not selected" (2 months). */
    REFERRED_TIMEOUT_DAYS("request.referredTimeoutDays", "60"),
    /** Referred: the job seeker is asked "Any news from the company?" this often (days). */
    STATUS_CHECK_EVERY_DAYS("request.statusCheckEveryDays", "7"),
    /** Paid referral: an unanswered "Any news?" question stops new requests after this long (hours). */
    STATUS_CHECK_ANSWER_HOURS("request.statusCheckAnswerHours", "48"),
    /** The referrer reported an interview: the job seeker is reminded this often until they answer (days). */
    INTERVIEW_CONFIRM_REMIND_DAYS("request.interviewConfirmReminderDays", "2"),
    /** How many days before an accepted / referred request closes the referrer is asked whether to give it more time. */
    EXTEND_ASK_DAYS_BEFORE("request.extendAskDaysBefore", "5"),
    /** Days the chat stays open after a request completes (to prepare for the interview). 0 closes it at once. */
    CHAT_OPEN_DAYS_AFTER_COMPLETION("chat.openDaysAfterCompletion", "14"),
    ALLOW_REREQUEST_AFTER_REJECTION("request.allowReRequestAfterRejection", "false"),
    CLEAR_INCLUDES_ACCEPTED("request.clearIncludesAccepted", "true"),
    PAYMENT_REMINDER_DAYS("payment.reminderDays", "1,3,7"),
    COMMISSION_DIRECT_PCT("payment.commissionDirectPct", "20"),
    COMMISSION_PLATFORM_PCT("payment.commissionPlatformPct", "25"),
    COMMISSION_OVERDUE_DAYS("payment.commissionOverdueDays", "7"),
    PLATFORM_INSTAPAY("payment.platformInstapay", ""),
    /** As InstaPay shows the platform account, e.g. INSIDER R**** */
    PLATFORM_INSTAPAY_NAME("payment.platformInstapayName", ""),
    /** InstaPay's payment link for the platform account (https://ipn.eg/...): opens InstaPay with us as the receiver. */
    PLATFORM_INSTAPAY_LINK("payment.platformInstapayLink", ""),
    /** Our Instagram page (https://www.instagram.com/...): "Follow us" in the app's settings; hidden while empty. */
    SOCIAL_INSTAGRAM_URL("social.instagramUrl", ""),
    /** Our Facebook page (https://www.facebook.com/...): "Follow us" in the app's settings; hidden while empty. */
    SOCIAL_FACEBOOK_URL("social.facebookUrl", "");

    private final String key;
    private final String defaultValue;

    SettingKey(String key, String defaultValue) {
        this.key = key;
        this.defaultValue = defaultValue;
    }

    public String key() { return key; }
    public String defaultValue() { return defaultValue; }

    public static SettingKey fromKey(String key) {
        for (SettingKey k : values()) if (k.key.equals(key)) return k;
        return null;
    }
}
