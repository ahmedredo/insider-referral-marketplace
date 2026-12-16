package com.insider.referral.request;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.EnumSet;
import java.util.Set;

import org.springframework.stereotype.Component;

import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

/**
 * When the chat of a request can be written in: from the referrer's review until the request ends, and for
 * {@link SettingKey#CHAT_OPEN_DAYS_AFTER_COMPLETION} days after it completes normally (fee confirmed, or a free
 * referral), so a job seeker who paid before the interview can still ask the referrer how to prepare.
 * A request closed after a report never reopens.
 */
@Component
public class ChatWindow {
    static final Set<RequestStatus> LIVE = EnumSet.of(RequestStatus.UNDER_REVIEW, RequestStatus.ACCEPTED,
            RequestStatus.REFERRED, RequestStatus.INTERVIEW_SCHEDULED, RequestStatus.PAID);

    private final RequestStatusHistoryRepository history;
    private final SettingsService settings;
    private final Clock clock;

    public ChatWindow(RequestStatusHistoryRepository history, SettingsService settings, Clock clock) {
        this.history = history;
        this.settings = settings;
        this.clock = clock;
    }

    /** Until when a completed request's chat stays open; null when it isn't completed or ended another way. */
    public Instant openUntil(ReferralRequest r) {
        if (r.getStatus() != RequestStatus.COMPLETED) return null;
        return history.findFirstByRequestIdAndToStatusOrderByCreatedAtDescIdDesc(r.getId(), RequestStatus.COMPLETED)
                .filter(h -> h.getReasonCode() == null || "FREE_REFERRAL".equals(h.getReasonCode()))
                .map(h -> h.getCreatedAt().plus(Duration.ofDays(settings.getInt(SettingKey.CHAT_OPEN_DAYS_AFTER_COMPLETION))))
                .orElse(null);
    }

    public boolean writable(ReferralRequest r) {
        if (LIVE.contains(r.getStatus())) return true;
        Instant until = openUntil(r);
        return until != null && Instant.now(clock).isBefore(until);
    }
}
