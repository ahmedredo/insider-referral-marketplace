package com.insider.referral.request;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.EnumSet;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import com.insider.referral.common.JobLock;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;

/**
 * Scheduled lifecycle jobs (spec 1, 6.2, 10). Each request is handled in its own transaction,
 * and each job runs on a single backend instance at a time ({@link JobLock}).
 */
@Component
public class RequestJobs {
    private static final Logger log = LoggerFactory.getLogger(RequestJobs.class);

    private final ReferralRequestRepository requests;
    private final ReferralRequestService service;
    private final NotificationService notifications;
    private final JobLock lock;
    private final Clock clock;
    private final RequestDeadlines deadlines;

    public RequestJobs(ReferralRequestRepository requests, ReferralRequestService service,
                       NotificationService notifications, JobLock lock, Clock clock,
                       RequestDeadlines deadlines) {
        this.deadlines = deadlines;
        this.requests = requests;
        this.service = service;
        this.notifications = notifications;
        this.lock = lock;
        this.clock = clock;
    }

    @Scheduled(fixedDelayString = "${app.jobs.expiry-delay:PT5M}")
    public void expireStale() {
        lock.runExclusive("expire-requests", () -> {
            for (Long id : requests.findExpiredIds(RequestStatus.PRE_REFERRAL, Instant.now(clock))) {
                try {
                    service.expire(id);
                } catch (RuntimeException e) {
                    log.warn("Expiring request {} failed", id, e);
                }
            }
            // referred to HR, and no interview reported in 30 days: nothing to pay, closed
            for (Long id : requests.findExpiredIds(EnumSet.of(RequestStatus.REFERRED), Instant.now(clock))) {
                try {
                    service.closeReferredWithoutInterview(id);
                } catch (RuntimeException e) {
                    log.warn("Closing referred request {} failed", id, e);
                }
            }
        });
    }

    /** "Request about to expire" to the referrer, 24h before (runs hourly, 1h window => sent once). */
    @Scheduled(cron = "0 0 * * * *")
    public void warnExpiringSoon() {
        lock.runExclusive("warn-expiring", () -> {
            Instant now = Instant.now(clock);
            Instant from = now.plus(Duration.ofHours(23));
            Instant to = now.plus(Duration.ofHours(24));
            for (ReferralRequest r : requests.findExpiringBetween(
                    EnumSet.of(RequestStatus.REQUESTED, RequestStatus.UNDER_REVIEW, RequestStatus.ACCEPTED), from, to)) {
                notifications.notify(r.getReferrerId(), NotificationType.REQUEST_EXPIRING_SOON,
                        Map.of("requestId", r.getId(), "expiresAt", r.getExpiresAt().toString(), "link", "/requests/" + r.getId()));
            }
            // "Still planning to refer?" / "Any news from HR?": once, as the question comes up
            Duration before = Duration.ofDays(deadlines.askDaysBefore());
            for (ReferralRequest r : requests.findExpiringBetween(EnumSet.of(RequestStatus.ACCEPTED, RequestStatus.REFERRED),
                    now.plus(before).minus(Duration.ofHours(1)), now.plus(before))) {
                try {
                    deadlines.ask(r);
                } catch (RuntimeException e) {
                    log.warn("Asking about more time on request {} failed", r.getId(), e);
                }
            }
        });
    }
}
