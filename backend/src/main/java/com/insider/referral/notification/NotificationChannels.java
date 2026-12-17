package com.insider.referral.notification;

import java.util.EnumSet;
import java.util.Set;

/**
 * Where each kind of notification goes. Every notification is saved and shown in the app and on the website (the
 * bell), and pushed to the phone once (repeats a moment later stay quiet, see NotificationService.QUIET_FOR).
 * No email: everything (account decisions included) comes to the phone and inside the app.
 */
public final class NotificationChannels {
    private NotificationChannels() {}

    /** Nothing is emailed: every notification comes to the phone (push) and inside the app and website. */
    static final Set<NotificationType> EMAIL = EnumSet.noneOf(NotificationType.class);

    public static boolean emails(NotificationType type) { return EMAIL.contains(type); }
}
