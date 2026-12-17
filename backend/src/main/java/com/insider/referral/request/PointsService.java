package com.insider.referral.request;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.TimeConfig;
import com.insider.referral.profile.CandidateProfile;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

/**
 * Spec 5: N points per day, reset (not accumulated) at 00:00 Africa/Cairo, 1 point per request,
 * refunded when a request ends for reasons that aren't the candidate's fault.
 * <p>Payment lock: once an interview is reported on one of their requests (by either side), the job seeker's
 * points read 0 and can't be spent until they send the payment with a proof. The stored balance is untouched,
 * so it comes back as it was (or freshly reset, on a new day).
 * Besides the midnight job, balances are lazily reset on access so a missed job run never
 * leaves a candidate stuck at zero.
 * <p>When an admin changes the daily points, today's number stays as it was for everyone (see
 * {@link #keepTodaysAllowance()}); the new number is given at the next reset, 00:00 Cairo.
 */
@Service
public class PointsService {
    private static final Logger log = LoggerFactory.getLogger(PointsService.class);
    /** The daily points in force today, kept when an admin changes them during the day: {@code 2026-12-16=10}. */
    static final String IN_FORCE_TODAY = "points.daily.inForceToday";

    /** {@code locked}: an unpaid interview holds the points; {@code lockedRequestId} is the request to pay for. */
    /** @param lockReason PAYMENT (an interview to confirm or pay) or STATUS_CHECK (an unanswered "Any news?"); null when not locked */
    public record PointsBalance(int balance, int dailyAllowance, Instant nextResetAt, boolean locked, Long lockedRequestId,
                                String lockReason) {
        public PointsBalance(int balance, int dailyAllowance, Instant nextResetAt) { this(balance, dailyAllowance, nextResetAt, false, null, null); }
    }

    private final CandidateProfileRepository profiles;
    private final ReferralRequestRepository requests;
    private final SettingsService settings;
    private final Clock clock;

    public PointsService(CandidateProfileRepository profiles, ReferralRequestRepository requests, SettingsService settings, Clock clock) {
        this.profiles = profiles;
        this.requests = requests;
        this.settings = settings;
        this.clock = clock;
    }

    @Transactional
    public PointsBalance balance(Long candidateId) {
        CandidateProfile p = lockedProfile(candidateId);
        // never "10 of 5": a balance given before a change still reads as a whole day's points
        int daily = Math.max(dailyAllowance(), p.getPointsBalance());
        Long unpaid = unpaidInterview(candidateId);
        if (unpaid != null) return new PointsBalance(0, daily, nextResetAt(), true, unpaid, "PAYMENT");
        Long unanswered = unansweredStatusCheck(candidateId);
        if (unanswered != null) return new PointsBalance(0, daily, nextResetAt(), true, unanswered, "STATUS_CHECK");
        return new PointsBalance(p.getPointsBalance(), daily, nextResetAt());
    }

    /** A paid referral whose "Any news?" question has gone unanswered too long (see {@link StatusChecks}), or null. */
    public Long unansweredStatusCheck(Long candidateId) {
        Instant askedBefore = Instant.now(clock).minus(java.time.Duration.ofHours(settings.getInt(SettingKey.STATUS_CHECK_ANSWER_HOURS)));
        return requests.statusCheckLockRequestIds(candidateId, askedBefore).stream().findFirst().orElse(null);
    }

    /** The request whose unpaid interview locks the points, or null. */
    public Long unpaidInterview(Long candidateId) {
        return requests.paymentLockRequestIds(candidateId).stream().findFirst().orElse(null);
    }

    /** @return points charged */
    @Transactional
    public int charge(Long candidateId) {
        int cost = settings.getInt(SettingKey.REQUEST_POINT_COST);
        if (unpaidInterview(candidateId) != null) {
            throw new ApiException(HttpStatus.CONFLICT, "POINTS_LOCKED_PAYMENT_DUE",
                    "Pay for your interview and attach the proof to use your points again");
        }
        if (unansweredStatusCheck(candidateId) != null) {
            throw new ApiException(HttpStatus.CONFLICT, "STATUS_CHECK_UNANSWERED",
                    "Answer our question about your referral (did you get an interview?) to send new requests");
        }
        CandidateProfile p = lockedProfile(candidateId);
        if (p.getPointsBalance() < cost) {
            throw new ApiException(HttpStatus.CONFLICT, "NOT_ENOUGH_POINTS", "No points left today");
        }
        p.setPointsBalance(p.getPointsBalance() - cost);
        return cost;
    }

    @Transactional
    public void refund(Long candidateId, int amount) {
        if (amount <= 0) return;
        CandidateProfile p = lockedProfile(candidateId);
        // Never above the daily allowance: unused points don't accumulate.
        p.setPointsBalance(Math.min(Math.max(dailyAllowance(), p.getPointsBalance()), p.getPointsBalance() + amount));
    }

    /** Idempotent (sets, not adds), so a second instance running it would be harmless; still locked to run once. */
    @Scheduled(cron = "0 0 0 * * *", zone = "Africa/Cairo")
    @Transactional
    public void dailyReset() {
        int n = profiles.resetAll(dailyAllowance(), Instant.now(clock));
        log.info("Daily points reset for {} candidates", n);
    }

    /** The points a candidate gets today: the admin's setting, unless it was changed today (then the old one). */
    public int dailyAllowance() {
        String kept = settings.internal(IN_FORCE_TODAY);
        if (kept != null) {
            String[] parts = kept.split("=", 2);
            if (parts.length == 2 && parts[0].equals(today().toString())) {
                try {
                    return Integer.parseInt(parts[1].trim());
                } catch (NumberFormatException ignored) {
                    // unreadable: fall back to the setting
                }
            }
        }
        return settings.getInt(SettingKey.DAILY_POINTS);
    }

    /**
     * Call before changing the daily points: keeps today's number for the rest of the day, so the new one starts
     * at the next midnight reset. A second change on the same day keeps the number the day started with.
     */
    @Transactional
    public void keepTodaysAllowance() {
        settings.putInternal(IN_FORCE_TODAY, today() + "=" + dailyAllowance());
    }

    private LocalDate today() {
        return LocalDate.now(clock.withZone(TimeConfig.CAIRO));
    }

    private CandidateProfile lockedProfile(Long candidateId) {
        CandidateProfile p = profiles.findForUpdate(candidateId)
                .orElseThrow(() -> ApiException.notFound("Candidate profile"));
        Instant todayStart = startOfToday();
        if (p.getPointsResetAt() == null || p.getPointsResetAt().isBefore(todayStart)) {
            p.setPointsBalance(dailyAllowance());
            p.setPointsResetAt(Instant.now(clock));
        }
        return p;
    }

    private Instant startOfToday() {
        return today().atStartOfDay(TimeConfig.CAIRO).toInstant();
    }

    private Instant nextResetAt() {
        return today().plusDays(1).atStartOfDay(TimeConfig.CAIRO).toInstant();
    }
}
