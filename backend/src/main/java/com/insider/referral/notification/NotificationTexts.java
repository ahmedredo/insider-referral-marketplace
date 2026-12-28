package com.insider.referral.notification;

import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Text for push notifications and emails (the apps render in-app text themselves). This is the English; phones whose
 * app is in Arabic get {@link ArabicNotificationTexts}. A new type or variant needs both.
 * Placeholders like {amount} are filled from the notification payload.
 */
public final class NotificationTexts {
    private NotificationTexts() {}

    private record Text(String title, String body) {}

    private static final Map<NotificationType, Text> TEXTS = Map.ofEntries(
            Map.entry(NotificationType.ACCOUNT_APPROVED, new Text("Your account is approved",
                    "Welcome aboard! Your account was reviewed and approved. {nextStep}")),
            Map.entry(NotificationType.ACCOUNT_UNBLOCKED, new Text("Your account is active again", "You can log in and use ProLink again.")),
            Map.entry(NotificationType.REPORT_OPENED, new Text("A report was opened", "A report was opened on {job}. Our team will review it and may contact you.")),
            Map.entry(NotificationType.ADMIN_ACCOUNT_TO_REVIEW, new Text("Accounts to review", "Accounts waiting for review: {count}. Latest: {name}.")),
            Map.entry(NotificationType.ADMIN_VERIFICATION_TO_REVIEW, new Text("LinkedIn checks to review", "LinkedIn checks waiting: {count}. Latest: {name} ({company}).")),
            Map.entry(NotificationType.ADMIN_NEW_REPORT, new Text("New reports", "Open reports to look at: {count}. Latest on request #{requestId}.")),
            Map.entry(NotificationType.ADMIN_NEW_FEEDBACK, new Text("New feedback", "Problems and suggestions to read: {count}.")),
            Map.entry(NotificationType.FEEDBACK_REPLY, new Text("We replied to your message", "Our team replied: {reply}")),
            Map.entry(NotificationType.ADMIN_PAYMENT_TO_CONFIRM, new Text("Payments to confirm", "Payments to confirm on the platform account: {count}. Latest: {amount} EGP for request #{requestId}.")),
            Map.entry(NotificationType.ADMIN_SKILL_TO_REVIEW, new Text("New skills to review", "New skills people added: {count}. Latest: {name}. Approve, merge into an existing one, or delete.")),
            Map.entry(NotificationType.ADMIN_COMMISSION_TO_CONFIRM, new Text("Commissions to confirm", "Commission proofs to check: {count}. Latest: {amount} EGP for request #{requestId}.")),
            Map.entry(NotificationType.ACCOUNT_REJECTED, new Text("Your account needs changes",
                    "Your account wasn't approved: {reasonLabel}. {note} Update your profile and ask for a review again.")),
            Map.entry(NotificationType.NEW_OPPORTUNITY_MATCH, new Text("A new opportunity for you", "{title} at {company}")),
            Map.entry(NotificationType.OPPORTUNITY_HANDED_OVER, new Text("You now manage a post", "The person who posted {title} stopped referring on it. It stays open, and you now manage it.")),
            Map.entry(NotificationType.NEW_OPPORTUNITY_IN_COMPANY, new Text("New opportunity at your company", "{title} at {company}. Want to offer consultation and referrals for it? Set your consultation fee.")),
            Map.entry(NotificationType.NEW_REQUEST, new Text("New referral request", "Someone asked you to review their CV for {opportunityTitle}.")),
            Map.entry(NotificationType.REQUEST_STATUS_CHANGED, new Text("Request update", "{job}: {statusLine}")),
            Map.entry(NotificationType.REQUEST_EXPIRING_SOON, new Text("A request is about to expire", "The request for {job} expires in 24 hours. Please respond.")),
            Map.entry(NotificationType.NEW_CHAT_MESSAGE, new Text("New message", "New messages ({count}) about {job}.")),
            Map.entry(NotificationType.PAYMENT_DUE, new Text("Consultation fee due", "Congrats on being selected for an interview! Your consultation fee of {amount} EGP is due for {job}. Your points are on hold until you pay it and attach the proof.")),
            Map.entry(NotificationType.PAYMENT_REMINDER, new Text("Consultation fee reminder", "The {amount} EGP consultation fee is still due for {job}.")),
            Map.entry(NotificationType.PAYMENT_MARKED_PAID, new Text("Consultation fee sent", "The candidate says they sent the {amount} EGP consultation fee for {job}. Please check and confirm.")),
            Map.entry(NotificationType.PAYMENT_CONFIRMED, new Text("Consultation fee confirmed", "The consultation fee for {job} is confirmed. Thank you!")),
            Map.entry(NotificationType.PAYOUT_SENT, new Text("Your payout was sent", "{amount} EGP was sent to you (reference {reference}).")),
            Map.entry(NotificationType.COMMISSION_DUE, new Text("Commission due", "Platform commission of {amount} EGP is due. Send it to ProLink's InstaPay shown on your Commissions page, then upload the proof to keep posting opportunities.")),
            Map.entry(NotificationType.COMMISSION_OVERDUE, new Text("Commission overdue", "Your commission of {amount} EGP is overdue. You can't accept new requests until it's paid.")),
            Map.entry(NotificationType.COMMISSION_CONFIRMED, new Text("Commission confirmed", "We received your commission of {amount} EGP. Thank you!")),
            Map.entry(NotificationType.COMMISSION_PROOF_REJECTED, new Text("Commission proof not accepted", "We couldn't accept your proof for the {amount} EGP commission: {reason}. Upload a new one to post jobs again.")),
            Map.entry(NotificationType.STILL_PLANNING_TO_REFER, new Text("Still planning to refer?", "The request for {job} closes in {days} days. Still planning to refer this job seeker? Give yourself more time, or let them know you can't.")),
            Map.entry(NotificationType.ANY_NEWS_FROM_HR, new Text("Any news from HR?", "The request for {job} closes in {days} days with no interview. Still waiting for HR? Give it more time.")),
            Map.entry(NotificationType.REFERRAL_TIME_EXTENDED, new Text("Your referrer needs more time", "Your referrer for {job} still plans to refer you and took more time.")),
            Map.entry(NotificationType.HR_WAIT_EXTENDED, new Text("Still waiting for HR", "Your referrer for {job} is still waiting for HR's reply and gave it more time.")),
            Map.entry(NotificationType.INTERVIEW_PREP, new Text("Your job seeker got an interview", "The job seeker you referred for {job} got an interview. They can message you now: help them prepare.")),
            Map.entry(NotificationType.STATUS_CHECK, new Text("Any news from {company}?", "Did you get an interview for {opportunityTitle}? Tap to answer: interview, not yet, or rejected.")),
            Map.entry(NotificationType.STATUS_CHECK_REMINDER, new Text("Please answer: any news from {company}?", "Tell us about {opportunityTitle}. If you don't answer by tomorrow, you can't send new requests until you do.")),
            Map.entry(NotificationType.INTERVIEW_CONFIRM_NEEDED, new Text("Did you get an interview?", "Your referrer says you got an interview for {job}. Open it and tell us what happened. Your points are on hold until you answer.")),
            Map.entry(NotificationType.NEW_PROOF, new Text("New proof", "A new proof was added to the request for {job}.")),
            Map.entry(NotificationType.VERIFICATION_APPROVED, new Text("You're verified", "Your profile is verified. You can now post opportunities and accept requests.")),
            Map.entry(NotificationType.VERIFICATION_REJECTED, new Text("Verification rejected", "Your verification was rejected: {reason}")),
            Map.entry(NotificationType.LINKEDIN_VERIFIED, new Text("LinkedIn verified", "Your LinkedIn profile is verified.")),
            Map.entry(NotificationType.LINKEDIN_REJECTED, new Text("LinkedIn not verified", "We couldn't verify your LinkedIn profile: {reason}")),
            Map.entry(NotificationType.REPORT_OUTCOME, new Text("Report resolved", "A report on {job} was resolved.")),
            Map.entry(NotificationType.ACCOUNT_BLOCKED, new Text("Account blocked", "Your account was blocked. Reason: {reason}")));

    /** Grouped job alerts that cover several jobs (payload variant MANY). */
    private static final Map<NotificationType, Text> MANY = Map.of(
            NotificationType.NEW_OPPORTUNITY_MATCH, new Text("New opportunities for you",
                    "{count} new opportunities match what you're looking for. Latest: {title} at {company}."),
            NotificationType.NEW_OPPORTUNITY_IN_COMPANY, new Text("New opportunities at your company",
                    "{count} new opportunities at {company}. Latest: {title}. Set your consultation fee to offer referrals."));

    /** Chat, by who it is for (variant) and whether there are more than one unread (.MANY). */
    private static final Map<String, Text> CHAT = Map.of(
            "REFERRER", new Text("New message", "A job seeker sent you a message about {job}. Open ProLink to reply."),
            "REFERRER.MANY", new Text("New message", "A job seeker sent you a message about {job}. Open ProLink to reply."),
            "SEEKER", new Text("New message from your referrer", "Your referrer sent you a message about {job}."),
            "SEEKER.MANY", new Text("New messages from your referrer", "Your referrer sent you {count} new messages about {job}."),
            "PLATFORM", new Text("Message from ProLink", "The ProLink team sent a message about {job}."),
            "PLATFORM.MANY", new Text("Messages from ProLink", "The ProLink team sent {count} messages about {job}."));

    private static Text text(NotificationType type, Map<String, Object> payload) {
        if (type == NotificationType.NEW_CHAT_MESSAGE && payload != null && payload.get("variant") != null) {
            boolean many = payload.get("count") instanceof Number c && c.intValue() > 1;
            Text chat = CHAT.get(payload.get("variant") + (many ? ".MANY" : ""));
            if (chat != null) return chat;
        }
        if (payload != null && "MANY".equals(payload.get("variant")) && MANY.containsKey(type)) return MANY.get(type);
        return TEXTS.get(type);
    }

    private static final Map<String, String> STATUS = Map.ofEntries(
            Map.entry("REQUESTED", "Requested"),
            Map.entry("UNDER_REVIEW", "Under review"),
            Map.entry("ACCEPTED", "Accepted"),
            Map.entry("REFERRED", "Referred to HR"),
            Map.entry("INTERVIEW_SCHEDULED", "Interview"),
            Map.entry("PAID", "Paid"),
            Map.entry("COMPLETED", "Completed"),
            Map.entry("REJECTED", "Not a match"),
            Map.entry("EXPIRED", "Expired"),
            Map.entry("CLOSED_BY_REFERRER", "Closed by referrer"),
            Map.entry("OPPORTUNITY_DELETED", "Opportunity removed"),
            Map.entry("NOT_SELECTED", "Not selected"),
            Map.entry("CANCELLED", "Cancelled"));

    /** What a status change means, in a sentence (the job seeker and the referrer both read it). */
    private static final Map<String, String> STATUS_LINE = Map.ofEntries(
            Map.entry("REQUESTED", "The request was sent."),
            Map.entry("UNDER_REVIEW", "The referrer is reviewing the CV."),
            Map.entry("ACCEPTED", "Accepted. The referrer plans to refer the CV."),
            Map.entry("REFERRED", "The CV was referred to HR."),
            Map.entry("INTERVIEW_SCHEDULED", "Interview confirmed. Good luck!"),
            Map.entry("PAID", "The consultation fee is paid."),
            Map.entry("COMPLETED", "Completed. This referral is all done."),
            Map.entry("REJECTED", "The referrer decided it isn't a match."),
            Map.entry("EXPIRED", "Expired. Time ran out before the next step."),
            Map.entry("EXPIRED.REQUESTED", "Expired. The referrer didn't answer in time."),
            Map.entry("EXPIRED.UNDER_REVIEW", "Expired. The referrer didn't answer in time."),
            Map.entry("EXPIRED.ACCEPTED", "Expired. The CV wasn't referred in time."),
            Map.entry("CLOSED_BY_REFERRER", "The referrer closed this request."),
            Map.entry("OPPORTUNITY_DELETED", "The job post was removed, so the request closed."),
            Map.entry("NOT_SELECTED", "Closed. Not selected this time."),
            Map.entry("CANCELLED", "The request was cancelled."));

    static String statusLine(Map<String, Object> payload) {
        String to = String.valueOf(payload.get("to"));
        String specific = STATUS_LINE.get(to + "." + payload.get("from"));
        if (specific != null) return specific;
        return STATUS_LINE.getOrDefault(to, "Now: " + STATUS.getOrDefault(to, to) + ".");
    }

    /** "Backend Engineer at Vodafone", or "request #5" when the job isn't known. */
    static String job(Map<String, Object> payload) {
        Object title = payload.get("opportunityTitle"), company = payload.get("company");
        if (title == null) return "request #" + payload.get("requestId");
        return company == null ? String.valueOf(title) : title + " at " + company;
    }

    private static final Map<String, String> REJECT_REASON = Map.of(
            "NAME_MISMATCH", "your name doesn't match your LinkedIn profile",
            "COMPANY_MISMATCH", "your company doesn't match your LinkedIn profile",
            "PHOTO_MISMATCH", "your photo doesn't match your LinkedIn profile",
            "LINKEDIN_INVALID", "we couldn't confirm your LinkedIn profile",
            "NICKNAME_INAPPROPRIATE", "your nickname isn't appropriate",
            "NICK_PHOTO_INAPPROPRIATE", "your nickname picture isn't appropriate",
            "FAKE_ACCOUNT", "the account doesn't look genuine",
            "OTHER", "see the note");

    private static final Map<String, String> NEXT_STEP = Map.of(
            "CANDIDATE", "You can now search opportunities and ask verified professionals for a CV review and referral.",
            "REFERRER", "You can now post opportunities and accept requests.",
            "REFERRER_VERIFY", "Next: verify your company with the LinkedIn code to start referring.",
            "BOTH", "You can now ask for referrals and refer others.",
            "BOTH_VERIFY", "You can now ask for referrals. To refer others, verify your company first.");

    private static final Pattern PLACEHOLDER = Pattern.compile("\\{(\\w+)}");

    public static String title(NotificationType type) { return title(type, null); }

    public static String title(NotificationType type, Map<String, Object> payload) {
        Text t = text(type, payload);
        if (t == null) return "Update";
        return payload == null ? t.title() : fill(t.title(), payload);
    }

    public static String body(NotificationType type, Map<String, Object> payload) {
        Text t = text(type, payload);
        return t == null ? "" : fill(t.body(), payload == null ? Map.of() : payload);
    }

    /** In the phone's language. */
    public static String title(NotificationType type, Map<String, Object> payload, DeviceToken.Lang lang) {
        return lang == DeviceToken.Lang.AR ? ArabicNotificationTexts.title(type, payload) : title(type, payload);
    }

    public static String body(NotificationType type, Map<String, Object> payload, DeviceToken.Lang lang) {
        return lang == DeviceToken.Lang.AR ? ArabicNotificationTexts.body(type, payload) : body(type, payload);
    }

    private static String fill(String template, Map<String, Object> payload) {
        Matcher m = PLACEHOLDER.matcher(template);
        StringBuilder sb = new StringBuilder();
        while (m.find()) {
            String key = m.group(1);
            Object v = key.equals("job") ? job(payload)
                    : key.equals("statusLine") ? statusLine(payload)
                    : key.equals("toLabel")
                    ? STATUS.getOrDefault(String.valueOf(payload.get("to")), String.valueOf(payload.get("to")))
                    : key.equals("nextStep") ? NEXT_STEP.getOrDefault(String.valueOf(payload.get("variant")), "")
                    : key.equals("reasonLabel")
                    ? REJECT_REASON.getOrDefault(String.valueOf(payload.get("reason")), String.valueOf(payload.get("reason")))
                    : payload.get(key);
            String text = v == null ? "" : String.valueOf(v);
            if (m.start() == 0 && !text.isEmpty()) text = Character.toUpperCase(text.charAt(0)) + text.substring(1); // starts the sentence
            m.appendReplacement(sb, Matcher.quoteReplacement(text));
        }
        m.appendTail(sb);
        return sb.toString();
    }
}
