package com.insider.referral.request;

public enum RequestEvent {
    OPEN,               // referrer opens the request
    ACCEPT,
    REJECT,
    MARK_REFERRED,      // "Sent to HR"
    MARK_INTERVIEW,
    MARK_NOT_SELECTED,  // HR rejected / no reply
    CONFIRM_PAYMENT,
    COMPLETE,
    EXPIRE,
    CLEAR,              // referrer bulk-closes their offer
    DELETE_OPPORTUNITY, // opportunity or offer deleted (or owner blocked)
    CANCEL,             // candidate blocked by admin
    CLOSE_AFTER_REPORT  // admin blocked the job seeker over a report: done on the referrer's side
}
