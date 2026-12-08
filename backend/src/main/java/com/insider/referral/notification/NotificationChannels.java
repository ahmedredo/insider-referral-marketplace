package com.insider.referral.notification;

import java.util.EnumSet;
import java.util.Set;

/**
 * Where each kind of notification goes. Every notification is saved and shown in the app and on the website (the
 * bell), and pushed to the phone once (repeats a moment later stay quiet, see NotificationService.QUIET_FOR).
 * Email is kept for what matters even when someone isn't using ProLink: decisions about their account, money they
 * owe or receive, and steps only they can take. Requests, status changes, chat, proofs and job alerts stay in the
 * app, so nobody's inbox fills up.
 */
public final class NotificationChannels {
    private NotificationChannels() {}

    static final Set<NotificationType> EMAIL = EnumSet.of(
            // the account
            NotificationType.ACCOUNT_APPROVED, NotificationType.ACCOUNT_REJECTED,
            NotificationType.ACCOUNT_BLOCKED, NotificationType.ACCOUNT_UNBLOCKED,
            NotificationType.VERIFICATION_APPROVED, NotificationType.VERIFICATION_REJECTED,
            NotificationType.LINKEDIN_REJECTED,
            // money
            NotificationType.PAYMENT_DUE, NotificationType.PAYOUT_SENT,
            NotificationType.COMMISSION_DUE, NotificationType.COMMISSION_OVERDUE, NotificationType.COMMISSION_PROOF_REJECTED,
            // steps that hold things up until this person answers, and reports
            NotificationType.INTERVIEW_CONFIRM_NEEDED, NotificationType.REPORT_OPENED, NotificationType.REPORT_OUTCOME);

    public static boolean emails(NotificationType type) { return EMAIL.contains(type); }
}
