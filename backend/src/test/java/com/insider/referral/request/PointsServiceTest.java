package com.insider.referral.request;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import com.insider.referral.profile.CandidateProfile;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.settings.Setting;
import com.insider.referral.settings.SettingRepository;
import com.insider.referral.settings.SettingsService;

/** Daily points: an admin's new number starts at the next midnight (Cairo), never in the middle of a day. */
class PointsServiceTest {
    static final long CANDIDATE = 1L;
    /** 15:00 in Cairo on 16 Dec. */
    static final Instant DAY1_AFTERNOON = Instant.parse("2026-12-16T13:00:00Z");
    /** 00:00 in Cairo on 17 Dec: the reset. */
    static final Instant DAY2_MIDNIGHT = Instant.parse("2026-12-16T22:00:00Z");

    CandidateProfileRepository profiles = mock(CandidateProfileRepository.class);
    ReferralRequestRepository requests = mock(ReferralRequestRepository.class);
    SettingRepository settingRepo = mock(SettingRepository.class);
    Map<String, String> stored = new HashMap<>();
    SettingsService settings = new SettingsService(settingRepo);
    MutableClock clock = new MutableClock(DAY1_AFTERNOON);
    PointsService points = new PointsService(profiles, requests, settings, clock);
    CandidateProfile profile = new CandidateProfile();

    @BeforeEach
    void setUp() {
        when(settingRepo.findAll()).thenAnswer(i -> stored.entrySet().stream().map(e -> new Setting(e.getKey(), e.getValue())).toList());
        when(settingRepo.findById(anyString())).thenAnswer(i -> Optional.ofNullable(stored.get(i.<String>getArgument(0)))
                .map(v -> new Setting(i.getArgument(0), v)));
        when(settingRepo.save(any())).thenAnswer(i -> {
            Setting s = i.getArgument(0);
            stored.put(s.getKey(), s.getValue());
            return s;
        });
        when(requests.paymentLockRequestIds(CANDIDATE)).thenReturn(List.of());
        profile.setUserId(CANDIDATE);
        profile.setPointsBalance(10);
        profile.setPointsResetAt(DAY1_AFTERNOON.minusSeconds(3600));
        when(profiles.findForUpdate(CANDIDATE)).thenReturn(Optional.of(profile));
        when(profiles.resetAll(anyInt(), any())).thenAnswer(i -> {
            profile.setPointsBalance(i.getArgument(0));
            profile.setPointsResetAt(i.getArgument(1));
            return 1;
        });
    }

    /** What the admin's Save does (VerificationController.updateSettings). */
    void adminSetsDailyPoints(String value) {
        points.keepTodaysAllowance();
        settings.update(Map.of("points.daily", value));
    }

    @Test
    void aChangeDuringTheDayStartsTomorrow() {
        assertThat(points.balance(CANDIDATE).dailyAllowance()).isEqualTo(10);

        adminSetsDailyPoints("5");

        // today: still 10 of 10, never "10 of 5"
        var today = points.balance(CANDIDATE);
        assertThat(today.balance()).isEqualTo(10);
        assertThat(today.dailyAllowance()).isEqualTo(10);
        assertThat(points.dailyAllowance()).isEqualTo(10);

        // tomorrow's reset gives everyone 5
        clock.now = DAY2_MIDNIGHT;
        points.dailyReset();
        var tomorrow = points.balance(CANDIDATE);
        assertThat(tomorrow.balance()).isEqualTo(5);
        assertThat(tomorrow.dailyAllowance()).isEqualTo(5);
    }

    @Test
    void aMissedMidnightJobStillGivesTheNewNumberTomorrow() {
        adminSetsDailyPoints("4");
        clock.now = DAY2_MIDNIGHT.plusSeconds(8 * 3600); // the job didn't run; the first visit resets lazily

        var tomorrow = points.balance(CANDIDATE);
        assertThat(tomorrow.balance()).isEqualTo(4);
        assertThat(tomorrow.dailyAllowance()).isEqualTo(4);
    }

    @Test
    void twoChangesOnTheSameDayKeepTheNumberTheDayStartedWith() {
        adminSetsDailyPoints("5");
        adminSetsDailyPoints("4");
        assertThat(points.balance(CANDIDATE).dailyAllowance()).isEqualTo(10);

        clock.now = DAY2_MIDNIGHT;
        points.dailyReset();
        assertThat(points.balance(CANDIDATE).balance()).isEqualTo(4);
    }

    @Test
    void aRaiseAlsoWaitsForTomorrow() {
        adminSetsDailyPoints("15");
        assertThat(points.balance(CANDIDATE).dailyAllowance()).isEqualTo(10);

        clock.now = DAY2_MIDNIGHT;
        points.dailyReset();
        assertThat(points.balance(CANDIDATE).balance()).isEqualTo(15);
    }

    @Test
    void aBalanceAboveTheAllowanceNeverReadsAsMoreThanAllLeft() {
        // a change made before this rule existed: 10 given today, setting already 5, nothing kept for today
        settings.update(Map.of("points.daily", "5"));
        var b = points.balance(CANDIDATE);
        assertThat(b.balance()).isEqualTo(10);
        assertThat(b.dailyAllowance()).isEqualTo(10);
    }

    @Test
    void refundsNeverGoAboveTodaysAllowance() {
        adminSetsDailyPoints("5");
        points.charge(CANDIDATE);
        points.charge(CANDIDATE);
        points.refund(CANDIDATE, 5);
        assertThat(profile.getPointsBalance()).isEqualTo(10);
    }

    static class MutableClock extends Clock {
        Instant now;

        MutableClock(Instant now) { this.now = now; }

        @Override public ZoneId getZone() { return ZoneOffset.UTC; }
        @Override public Clock withZone(ZoneId zone) {
            MutableClock self = this;
            return new Clock() {
                @Override public ZoneId getZone() { return zone; }
                @Override public Clock withZone(ZoneId z) { return self.withZone(z); }
                @Override public Instant instant() { return self.now; }
            };
        }
        @Override public Instant instant() { return now; }
    }
}
