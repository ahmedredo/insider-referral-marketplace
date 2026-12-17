package com.insider.referral.request;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.JobLock;
import com.insider.referral.company.CompanyRepository;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.opportunity.OpportunityRepository;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

/**
 * Keeping the referred step honest, without assuming anything from silence:
 * <ul>
 * <li>Referred to HR: every 7 days the job seeker is asked "Any news from the company?" (I got an interview / not yet /
 * I was rejected), for the 2 months the step lasts. On a paid referral a reminder follows a day later, and after 2 days
 * without an answer they can't send new requests until they answer. A free referral is asked too, with no lock.</li>
 * <li>The referrer reported an interview: the job seeker is reminded every 2 days until they confirm it or say it
 * didn't happen (their points are already on hold).</li>
 * </ul>
 * The referrer hears only about an interview; "not yet" and "rejected" go to nobody.
 */
@Component
public class StatusChecks {
    public enum Answer { INTERVIEW, NOT_YET, REJECTED }

    private static final Logger log = LoggerFactory.getLogger(StatusChecks.class);

    private final ReferralRequestRepository requests;
    private final ReferralRequestService service;
    private final OpportunityRepository opportunities;
    private final CompanyRepository companies;
    private final NotificationService notifications;
    private final SettingsService settings;
    private final JobLock lock;
    private final TransactionTemplate tx;
    private final Clock clock;

    public StatusChecks(ReferralRequestRepository requests, ReferralRequestService service, OpportunityRepository opportunities,
                        CompanyRepository companies, NotificationService notifications, SettingsService settings,
                        JobLock lock, TransactionTemplate tx, Clock clock) {
        this.requests = requests;
        this.service = service;
        this.opportunities = opportunities;
        this.companies = companies;
        this.notifications = notifications;
        this.settings = settings;
        this.lock = lock;
        this.tx = tx;
        this.clock = clock;
    }

    // ------------------------------------------------------------------ the job seeker answers

    @Transactional
    public ReferralRequest answer(Long candidateId, Long requestId, Answer answer) {
        if (answer == null) throw ApiException.badRequest("ANSWER_REQUIRED", "Pick an answer");
        ReferralRequest r = requests.findForUpdate(requestId).orElseThrow(() -> ApiException.notFound("Request"));
        if (!r.getCandidateId().equals(candidateId)) throw new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND", "Request not found");
        if (r.getStatus() != RequestStatus.REFERRED) {
            throw ApiException.conflict("NOTHING_TO_ANSWER", "This request isn't waiting for news from the company");
        }
        return switch (answer) {
            // the referrer is told (and asked to help them prepare); the fee is due, or a free referral is done
            case INTERVIEW -> service.markInterview(Actor.candidate(candidateId), requestId);
            case REJECTED -> service.seekerWasRejected(candidateId, requestId);
            case NOT_YET -> {
                if (r.getStatusCheckAskedAt() == null) {
                    throw ApiException.conflict("NOTHING_TO_ANSWER", "There is no question waiting for your answer");
                }
                // asked again in a week (the request still closes at the end of the 2 months)
                Instant now = Instant.now(clock);
                r.setStatusCheckAskedAt(null);
                r.setStatusCheckReminded(false);
                r.setStatusCheckNextAt(now.plus(Duration.ofDays(settings.getInt(SettingKey.STATUS_CHECK_EVERY_DAYS))));
                r.setUpdatedAt(now);
                yield r;
            }
        };
    }

    /** When an open question starts stopping new requests (paid referrals only), or null. */
    public Instant locksAt(ReferralRequest r) {
        if (r.getStatus() != RequestStatus.REFERRED || r.getStatusCheckAskedAt() == null || ReferralRequestService.isFree(r)) return null;
        return r.getStatusCheckAskedAt().plus(answerWindow());
    }

    private Duration answerWindow() { return Duration.ofHours(settings.getInt(SettingKey.STATUS_CHECK_ANSWER_HOURS)); }

    // ------------------------------------------------------------------ the jobs

    @Scheduled(fixedDelayString = "${app.jobs.status-check-delay:PT10M}")
    public void run() {
        lock.runExclusive("status-checks", () -> {
            Instant now = Instant.now(clock);
            for (Long id : requests.findStatusChecksDue(now)) each(id, this::ask);
            // a day after the question, once (paid referrals): tomorrow it stops new requests
            for (Long id : requests.findStatusChecksToRemind(now.minus(answerWindow().dividedBy(2)))) each(id, this::remind);
            Duration every = Duration.ofDays(settings.getInt(SettingKey.INTERVIEW_CONFIRM_REMIND_DAYS));
            for (Long id : requests.findInterviewClaimsToRemind(now.minus(every))) each(id, this::remindInterviewClaim);
        });
    }

    private void each(Long id, java.util.function.Consumer<ReferralRequest> step) {
        try {
            tx.executeWithoutResult(s -> requests.findForUpdate(id).ifPresent(step));
        } catch (RuntimeException e) {
            log.warn("Status check on request {} failed", id, e);
        }
    }

    void ask(ReferralRequest r) {
        Instant now = Instant.now(clock);
        if (r.getStatus() != RequestStatus.REFERRED || r.isDisputed() || r.getStatusCheckAskedAt() != null
                || r.getStatusCheckNextAt() == null || r.getStatusCheckNextAt().isAfter(now)) return; // changed since
        r.setStatusCheckAskedAt(now);
        r.setStatusCheckReminded(false);
        r.setStatusCheckNextAt(null);
        notifications.notify(r.getCandidateId(), NotificationType.STATUS_CHECK, payload(r));
    }

    void remind(ReferralRequest r) {
        if (r.getStatus() != RequestStatus.REFERRED || r.getStatusCheckAskedAt() == null || r.isStatusCheckReminded()) return;
        r.setStatusCheckReminded(true);
        notifications.notify(r.getCandidateId(), NotificationType.STATUS_CHECK_REMINDER, payload(r));
    }

    void remindInterviewClaim(ReferralRequest r) {
        if (r.getStatus() != RequestStatus.INTERVIEW_SCHEDULED || r.getInterviewClaimedAt() == null) return;
        r.setInterviewRemindedAt(Instant.now(clock));
        notifications.notify(r.getCandidateId(), NotificationType.INTERVIEW_CONFIRM_NEEDED,
                Map.of("requestId", r.getId(), "link", "/requests/" + r.getId()));
    }

    private Map<String, Object> payload(ReferralRequest r) {
        Map<String, Object> p = new HashMap<>();
        p.put("requestId", r.getId());
        p.put("link", "/requests/" + r.getId());
        opportunities.findById(r.getOpportunityId()).ifPresent(o -> {
            p.put("opportunityTitle", o.getTitle());
            companies.findById(o.getCompanyId()).ifPresent(c -> p.put("company", c.getName()));
        });
        p.putIfAbsent("opportunityTitle", "your referral");
        p.putIfAbsent("company", "the company");
        return p;
    }
}
