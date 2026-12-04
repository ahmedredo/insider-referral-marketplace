package com.insider.referral.payment;

import java.time.Clock;
import java.time.Instant;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import com.insider.referral.request.ReferralRequestService.CommissionGate;

/** Commission gate for the request service + scheduled payment jobs. */
@Component
public class PaymentSupport implements CommissionGate {
    private static final Logger log = LoggerFactory.getLogger(PaymentSupport.class);

    private final CommissionDueRepository commissions;
    private final PaymentService payments;
    private final Clock clock;
    private final com.insider.referral.common.JobLock lock;

    public PaymentSupport(CommissionDueRepository commissions, @org.springframework.context.annotation.Lazy PaymentService payments, Clock clock,
                          com.insider.referral.common.JobLock lock) {
        this.lock = lock;
        this.commissions = commissions;
        this.payments = payments;
        this.clock = clock;
    }

    /** Unpaid commission past its due date blocks accepting new requests (spec 8). */
    @Override
    public boolean hasOverdueCommission(Long referrerId) {
        return commissions.existsByReferrerIdAndStatusAndDueAtBefore(referrerId, CommissionDue.Status.PENDING, Instant.now(clock));
    }

    /** A commission with no payment proof yet blocks posting; one whose proof waits for review doesn't. */
    @Override
    public boolean hasUnpaidCommission(Long referrerId) {
        return commissions.existsByReferrerIdAndStatus(referrerId, CommissionDue.Status.PENDING);
    }

    /** An admin rejected a commission proof: posting waits for a new one. */
    @Override
    public boolean hasRejectedCommissionProof(Long referrerId) {
        return commissions.existsByReferrerIdAndStatus(referrerId, CommissionDue.Status.PROOF_REJECTED);
    }

    @Scheduled(cron = "0 0 10 * * *", zone = "Africa/Cairo")
    public void dailyPaymentJobs() {
        lock.runExclusive("payment-reminders", () -> log.info("Payment reminders sent: {}, overdue commissions notified: {}",
                payments.sendScheduledReminders(), payments.notifyOverdueCommissions()));
    }
}
