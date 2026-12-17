package com.insider.referral.request;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Optional;

import org.junit.jupiter.api.Test;

import com.insider.referral.notification.NotificationService;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

/** More time for an accepted request: one period at a time, asked near the end, never past the maximum. */
class RequestDeadlinesTest {
    private final Instant now = Instant.parse("2026-12-16T10:00:00Z");
    private final RequestStatusHistoryRepository history = mock(RequestStatusHistoryRepository.class);
    private final SettingsService settings = mock(SettingsService.class);
    private final RequestDeadlines deadlines = new RequestDeadlines(mock(ReferralRequestRepository.class), history, settings,
            mock(NotificationService.class), Clock.fixed(now, ZoneOffset.UTC));

    {
        for (SettingKey k : new SettingKey[]{SettingKey.ACCEPTED_TIMEOUT_DAYS, SettingKey.ACCEPTED_MAX_DAYS,
                SettingKey.REFERRED_TIMEOUT_DAYS, SettingKey.EXTEND_ASK_DAYS_BEFORE}) {
            when(settings.getInt(k)).thenReturn(Integer.parseInt(k.defaultValue()));
        }
    }

    @Test
    void askedOnlyInTheLastDaysAndExtendedByOnePeriod() {
        ReferralRequest r = request(RequestStatus.ACCEPTED, now.minus(Duration.ofDays(15)), now.plus(Duration.ofDays(6)));
        assertThat(deadlines.askNow(r)).isFalse();
        r.setExpiresAt(now.plus(Duration.ofDays(4)));
        assertThat(deadlines.askNow(r)).isTrue();
        assertThat(deadlines.extendedDeadline(r)).isEqualTo(now.plus(Duration.ofDays(25)));
    }

    @Test
    void neverPastTheMaximum() {
        // accepted 50 days ago, closes in 3: one more period would pass 60 days, so it stops at day 60
        ReferralRequest r = request(RequestStatus.ACCEPTED, now.minus(Duration.ofDays(50)), now.plus(Duration.ofDays(3)));
        assertThat(deadlines.extendedDeadline(r)).isEqualTo(now.plus(Duration.ofDays(10)));
        // at the maximum: no more questions
        r.setExpiresAt(now.plus(Duration.ofDays(10)));
        assertThat(deadlines.extendedDeadline(r)).isNull();
        assertThat(deadlines.askNow(r)).isFalse();
    }

    @Test
    void otherStepsAreNeverExtended() {
        assertThat(deadlines.askNow(request(RequestStatus.UNDER_REVIEW, now.minus(Duration.ofDays(1)), now.plus(Duration.ofHours(2))))).isFalse();
        assertThat(deadlines.askNow(request(RequestStatus.INTERVIEW_SCHEDULED, now.minus(Duration.ofDays(1)), null))).isFalse();
        // referred: 2 months, no extensions (the job seeker is asked every week instead)
        ReferralRequest referred = request(RequestStatus.REFERRED, now.minus(Duration.ofDays(57)), now.plus(Duration.ofDays(2)));
        assertThat(deadlines.extendedDeadline(referred)).isNull();
        assertThat(deadlines.askNow(referred)).isFalse();
    }

    private ReferralRequest request(RequestStatus status, Instant since, Instant expiresAt) {
        ReferralRequest r = new ReferralRequest();
        r.setId(9L);
        r.setStatus(status);
        r.setExpiresAt(expiresAt);
        RequestStatusHistory h = new RequestStatusHistory();
        h.setToStatus(status);
        h.setCreatedAt(since);
        when(history.findFirstByRequestIdAndToStatusOrderByCreatedAtDescIdDesc(9L, status)).thenReturn(Optional.of(h));
        return r;
    }
}
