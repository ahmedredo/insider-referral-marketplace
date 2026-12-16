package com.insider.referral.request;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

/**
 * More time for the referrer, asked as a question rather than a status. Shortly before an accepted request (not referred
 * yet) or a referred one (no interview yet) closes, the referrer is asked "Still planning to refer?" / "Any news from
 * HR?"; saying yes pushes the deadline by one more period, never past a maximum counted from when the request got to
 * that step. Only the referrer answers; the job seeker is told.
 */
@Component
public class RequestDeadlines {
    private final ReferralRequestRepository requests;
    private final RequestStatusHistoryRepository history;
    private final SettingsService settings;
    private final NotificationService notifications;
    private final Clock clock;

    public RequestDeadlines(ReferralRequestRepository requests, RequestStatusHistoryRepository history,
                            SettingsService settings, NotificationService notifications, Clock clock) {
        this.requests = requests;
        this.history = history;
        this.settings = settings;
        this.notifications = notifications;
        this.clock = clock;
    }

    /** The deadline after one more period, capped at the maximum; null when it can't move (wrong step, or at the cap). */
    public Instant extendedDeadline(ReferralRequest r) {
        if (r.getExpiresAt() == null) return null;
        SettingKey step, max;
        switch (r.getStatus()) {
            case ACCEPTED -> { step = SettingKey.ACCEPTED_TIMEOUT_DAYS; max = SettingKey.ACCEPTED_MAX_DAYS; }
            case REFERRED -> { step = SettingKey.REFERRED_TIMEOUT_DAYS; max = SettingKey.REFERRED_MAX_DAYS; }
            default -> { return null; }
        }
        Instant since = history.findFirstByRequestIdAndToStatusOrderByCreatedAtDescIdDesc(r.getId(), r.getStatus())
                .map(RequestStatusHistory::getCreatedAt).orElse(r.getUpdatedAt());
        if (since == null) return null;
        Instant cap = since.plus(Duration.ofDays(settings.getInt(max)));
        Instant next = r.getExpiresAt().plus(Duration.ofDays(settings.getInt(step)));
        if (next.isAfter(cap)) next = cap;
        return next.isAfter(r.getExpiresAt()) ? next : null;
    }

    public int askDaysBefore() { return settings.getInt(SettingKey.EXTEND_ASK_DAYS_BEFORE); }

    /** The question is up: the deadline is close and it can still move. */
    public boolean askNow(ReferralRequest r) {
        if (r.getExpiresAt() == null) return false;
        Instant askFrom = r.getExpiresAt().minus(Duration.ofDays(settings.getInt(SettingKey.EXTEND_ASK_DAYS_BEFORE)));
        return !Instant.now(clock).isBefore(askFrom) && extendedDeadline(r) != null;
    }

    /** The referrer answered yes: the deadline moves by one period (up to the maximum), the job seeker is told. */
    @Transactional
    public ReferralRequest extend(Long referrerId, Long requestId) {
        ReferralRequest r = requests.findForUpdate(requestId).orElseThrow(() -> ApiException.notFound("Request"));
        if (!r.getReferrerId().equals(referrerId)) throw new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND", "Request not found");
        if (!askNow(r)) throw ApiException.conflict("EXTEND_NOT_AVAILABLE", "More time can't be added to this request now");
        Instant now = Instant.now(clock);
        r.setExpiresAt(extendedDeadline(r));
        r.setUpdatedAt(now);
        NotificationType told = r.getStatus() == RequestStatus.ACCEPTED ? NotificationType.REFERRAL_TIME_EXTENDED
                : NotificationType.HR_WAIT_EXTENDED;
        notifications.notify(r.getCandidateId(), told, Map.of("requestId", r.getId(), "link", "/requests/" + r.getId()));
        return r;
    }

    /** Sends the question to the referrer once, when it comes up (the hourly job passes the hour that just went by). */
    public void ask(ReferralRequest r) {
        if (!askNow(r)) return;
        NotificationType q = r.getStatus() == RequestStatus.ACCEPTED ? NotificationType.STILL_PLANNING_TO_REFER
                : NotificationType.ANY_NEWS_FROM_HR;
        notifications.notify(r.getReferrerId(), q, Map.of("requestId", r.getId(),
                "days", settings.getInt(SettingKey.EXTEND_ASK_DAYS_BEFORE), "link", "/requests/" + r.getId()));
    }
}
