package com.insider.referral.notification;

import java.util.EnumSet;
import java.util.Set;

/**
 * Where each kind of notification goes. Every notification is saved and shown in the app and on the website (the
 * bell), and pushed to the phone once (repeats a moment later stay quiet, see NotificationService.QUIET_FOR).
 * Email only for decisions about the account itself, which people may need to see when they aren't using ProLink
 * (or, when blocked, can't). Everything else (requests, chat, money, verification, reports, job alerts) stays in the
 * app and on the phone, so nobody's inbox fills up.
 */
public final class NotificationChannels {
    private NotificationChannels() {}

    static final Set<NotificationType> EMAIL = EnumSet.of(
            NotificationType.ACCOUNT_APPROVED, NotificationType.ACCOUNT_REJECTED,
            NotificationType.ACCOUNT_BLOCKED, NotificationType.ACCOUNT_UNBLOCKED);

    public static boolean emails(NotificationType type) { return EMAIL.contains(type); }
}
