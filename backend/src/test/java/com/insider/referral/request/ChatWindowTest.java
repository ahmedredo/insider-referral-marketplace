package com.insider.referral.request;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Optional;

import org.junit.jupiter.api.Test;

import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

/** The chat stays open for some days after a normal completion, never after a request closed over a report. */
class ChatWindowTest {
    private final Instant now = Instant.parse("2026-12-16T10:00:00Z");
    private final RequestStatusHistoryRepository history = mock(RequestStatusHistoryRepository.class);
    private final SettingsService settings = mock(SettingsService.class);
    private final ChatWindow window = new ChatWindow(history, settings, Clock.fixed(now, ZoneOffset.UTC));

    {
        when(settings.getInt(SettingKey.CHAT_OPEN_DAYS_AFTER_COMPLETION)).thenReturn(14);
    }

    @Test
    void liveRequestsAreOpenAndOthersFollowTheirStatus() {
        assertThat(window.writable(request(RequestStatus.REFERRED))).isTrue();
        assertThat(window.writable(request(RequestStatus.PAID))).isTrue();
        assertThat(window.writable(request(RequestStatus.REQUESTED))).isFalse();
        assertThat(window.writable(request(RequestStatus.REJECTED))).isFalse();
    }

    @Test
    void aCompletedRequestStaysOpenFor14Days() {
        completed(null, now.minus(Duration.ofDays(13)));
        assertThat(window.writable(request(RequestStatus.COMPLETED))).isTrue();
        assertThat(window.openUntil(request(RequestStatus.COMPLETED))).isEqualTo(now.plus(Duration.ofDays(1)));

        completed(null, now.minus(Duration.ofDays(15)));
        assertThat(window.writable(request(RequestStatus.COMPLETED))).isFalse();

        completed("FREE_REFERRAL", now.minus(Duration.ofDays(2)));
        assertThat(window.writable(request(RequestStatus.COMPLETED))).isTrue();
    }

    @Test
    void closedAfterAReportNeverReopens() {
        completed("CLOSED_AFTER_REPORT", now.minus(Duration.ofHours(1)));
        assertThat(window.writable(request(RequestStatus.COMPLETED))).isFalse();
        assertThat(window.openUntil(request(RequestStatus.COMPLETED))).isNull();
    }

    private void completed(String reason, Instant at) {
        RequestStatusHistory h = new RequestStatusHistory();
        h.setToStatus(RequestStatus.COMPLETED);
        h.setReasonCode(reason);
        h.setCreatedAt(at);
        when(history.findFirstByRequestIdAndToStatusOrderByCreatedAtDescIdDesc(7L, RequestStatus.COMPLETED)).thenReturn(Optional.of(h));
    }

    private static ReferralRequest request(RequestStatus status) {
        ReferralRequest r = new ReferralRequest();
        r.setId(7L);
        r.setStatus(status);
        return r;
    }
}
