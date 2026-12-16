package com.insider.referral.payment;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Map;

import org.springframework.context.event.EventListener;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.AuditService;
import com.insider.referral.common.TimeConfig;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.payment.PaymentProvider.PaymentInstructions;
import com.insider.referral.profile.ReferrerProfile;
import com.insider.referral.profile.ReferrerProfile.PayoutMode;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.request.ActorType;
import com.insider.referral.request.Proof;
import com.insider.referral.request.ProofService;
import com.insider.referral.request.ReferralRequest;
import com.insider.referral.request.ReferralRequestService;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.request.ReferralRequestService.PaymentDueEvent;
import com.insider.referral.request.RequestStatus;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

/** Spec 8: manual InstaPay payments in both modes, commission dues, reminders. */
@Service
public class PaymentService {
    private static final BigDecimal HUNDRED = BigDecimal.valueOf(100);

    /**
     * Per-viewer view. The candidate sees where to pay; the referrer sees what they net;
     * neither sees anything about the other beyond that.
     */
    public record PaymentView(Long id, Long requestId, PayoutMode mode, Payment.Status status, BigDecimal amount,
                              BigDecimal commissionPct, BigDecimal commissionAmount, BigDecimal referrerNet,
                              PaymentInstructions instructions, String payoutReference, Instant dueAt,
                              Instant paidMarkedAt, Instant confirmedAt, Instant payoutAt) {}

    public record CommissionView(Long id, Long paymentId, Long requestId, BigDecimal amount, CommissionDue.Status status,
                                 Instant dueAt, boolean overdue, Long proofFileId, Instant createdAt,
                                 /** Why the admin rejected the last proof (PROOF_REJECTED only). */
                                 String rejectReason,
                                 /** Where to send it: our InstaPay, while it is still to pay (PENDING or PROOF_REJECTED). */
                                 PaymentInstructions instructions) {}

    private final PaymentRepository payments;
    private final CommissionDueRepository commissions;
    private final ReferralRequestService requests;
    private final ReferrerProfileRepository referrers;
    private final ProofService proofs;
    private final PaymentProvider provider;
    private final NotificationService notifications;
    private final SettingsService settings;
    private final AuditService audit;
    private final Clock clock;

    public PaymentService(PaymentRepository payments, CommissionDueRepository commissions, ReferralRequestService requests,
                          ReferrerProfileRepository referrers, ProofService proofs, PaymentProvider provider,
                          NotificationService notifications, SettingsService settings, AuditService audit, Clock clock) {
        this.payments = payments;
        this.commissions = commissions;
        this.requests = requests;
        this.referrers = referrers;
        this.proofs = proofs;
        this.provider = provider;
        this.notifications = notifications;
        this.settings = settings;
        this.audit = audit;
        this.clock = clock;
    }

    public static BigDecimal commission(BigDecimal amount, BigDecimal pct) {
        return amount.multiply(pct).divide(HUNDRED, 2, RoundingMode.HALF_UP);
    }

    // ------------------------------------------------------------------ creation

    /** Runs inside the transaction that made the payment due (interview confirmed). Idempotent. */
    @EventListener
    @Transactional
    public void onPaymentDue(PaymentDueEvent e) {
        if (payments.findByRequestId(e.requestId()).isPresent()) return;
        ReferralRequest r = requests.getVisible(e.requestId(), Actor.SYSTEM);
        if (ReferralRequestService.isFree(r)) return; // a free referral: nothing to pay, no commission
        PayoutMode mode = r.getPayoutMode() == null ? PayoutMode.DIRECT : r.getPayoutMode();
        BigDecimal pct = settings.getDecimal(mode == PayoutMode.DIRECT ? SettingKey.COMMISSION_DIRECT_PCT : SettingKey.COMMISSION_PLATFORM_PCT);
        Instant now = Instant.now(clock);

        Payment p = new Payment();
        p.setRequestId(r.getId());
        p.setMode(mode);
        p.setAmount(r.getPrice());
        p.setCommissionPct(pct);
        p.setCommissionAmount(commission(r.getPrice(), pct));
        p.setPayerId(r.getCandidateId());
        p.setPayeeId(r.getReferrerId());
        p.setStatus(Payment.Status.DUE);
        p.setDueAt(now);
        p.setCreatedAt(now);
        p.setProvider(provider.name());
        payments.save(p);

        notifications.notify(r.getCandidateId(), NotificationType.PAYMENT_DUE,
                Map.of("requestId", r.getId(), "amount", r.getPrice(), "link", "/requests/" + r.getId()));
    }

    // ------------------------------------------------------------------ parties

    public PaymentView view(Actor actor, Long requestId) {
        ReferralRequest r = requests.getVisible(requestId, actor);
        Payment p = payments.findByRequestId(requestId).orElseThrow(() -> ApiException.notFound("Payment"));
        return toView(p, r, actor.type());
    }

    /** Candidate: "I paid" + transfer screenshot. */
    @Transactional
    public PaymentView markPaid(Long candidateId, Long requestId, Long proofFileId) {
        if (proofFileId == null) throw ApiException.badRequest("PROOF_REQUIRED", "Attach the transfer screenshot");
        ReferralRequest r = requests.getVisible(requestId, Actor.candidate(candidateId));
        Payment p = lock(requestId);
        if (p.getStatus() != Payment.Status.DUE) throw ApiException.conflict("PAYMENT_NOT_DUE", "This payment is not waiting for you");
        proofs.record(r, candidateId, Proof.Type.PAYMENT, proofFileId);
        p.setStatus(Payment.Status.MARKED_PAID);
        p.setPaidMarkedAt(Instant.now(clock));
        notifications.notify(r.getReferrerId(), NotificationType.PAYMENT_MARKED_PAID,
                Map.of("requestId", requestId, "amount", p.getAmount(), "link", "/requests/" + requestId));
        if (p.getMode() == com.insider.referral.profile.ReferrerProfile.PayoutMode.PLATFORM) {   // the money came to us
            notifications.notifyAdmins(NotificationType.ADMIN_PAYMENT_TO_CONFIRM,
                    Map.of("requestId", requestId, "amount", p.getAmount(), "link", "/admin/payments"));
        }
        return toView(p, r, ActorType.CANDIDATE);
    }

    /** Direct mode: referrer confirms they received the money. Creates the commission due. */
    @Transactional
    public PaymentView confirmByReferrer(Long referrerId, Long requestId) {
        ReferralRequest r = requests.getVisible(requestId, Actor.referrer(referrerId));
        Payment p = lock(requestId);
        if (p.getMode() != PayoutMode.DIRECT) throw ApiException.forbidden("Via-platform payments are confirmed by the platform");
        if (p.getStatus() != Payment.Status.DUE && p.getStatus() != Payment.Status.MARKED_PAID) {
            throw ApiException.conflict("PAYMENT_ALREADY_CONFIRMED", "Already confirmed");
        }
        confirm(p, r, referrerId, Actor.referrer(referrerId));

        Instant now = Instant.now(clock);
        CommissionDue c = new CommissionDue();
        c.setReferrerId(referrerId);
        c.setPaymentId(p.getId());
        c.setAmount(p.getCommissionAmount());
        c.setStatus(CommissionDue.Status.PENDING);
        c.setCreatedAt(now);
        c.setDueAt(now.plus(Duration.ofDays(settings.getInt(SettingKey.COMMISSION_OVERDUE_DAYS))));
        commissions.save(c);
        notifications.notify(referrerId, NotificationType.COMMISSION_DUE, Map.of("requestId", requestId,
                "amount", c.getAmount(), "dueAt", c.getDueAt().toString(), "link", "/referrer/commissions"));
        return toView(p, r, ActorType.REFERRER);
    }

    /** Referrer's "Remind candidate" button, at most once a day. */
    @Transactional
    public PaymentView remind(Long referrerId, Long requestId) {
        ReferralRequest r = requests.getVisible(requestId, Actor.referrer(referrerId));
        Payment p = lock(requestId);
        if (p.getStatus() != Payment.Status.DUE) throw ApiException.conflict("PAYMENT_NOT_DUE", "Nothing to remind about");
        Instant now = Instant.now(clock);
        if (p.getLastReminderAt() != null && p.getLastReminderAt().isAfter(now.minus(Duration.ofHours(24)))) {
            throw ApiException.conflict("REMINDED_RECENTLY", "You can remind once a day");
        }
        sendReminder(p, r.getCandidateId(), now);
        return toView(p, r, ActorType.REFERRER);
    }

    public List<CommissionView> myCommissions(Long referrerId) {
        return commissions.findByReferrerIdOrderByCreatedAtDesc(referrerId).stream().map(this::toView).toList();
    }

    /** Referrer paid the platform its cut and uploads the transfer proof. */
    @Transactional
    public CommissionView uploadCommissionProof(Long referrerId, Long commissionId, Long fileId) {
        CommissionDue c = commissions.findForUpdate(commissionId).orElseThrow(() -> ApiException.notFound("Commission"));
        if (!c.getReferrerId().equals(referrerId)) throw ApiException.notFound("Commission");
        if (c.getStatus() == CommissionDue.Status.CONFIRMED) throw ApiException.conflict("ALREADY_CONFIRMED", "Already confirmed");
        Payment p = payments.findById(c.getPaymentId()).orElseThrow();
        ReferralRequest r = requests.getVisible(p.getRequestId(), Actor.referrer(referrerId));
        proofs.record(r, referrerId, Proof.Type.COMMISSION, fileId);
        c.setProofFileId(fileId);
        c.setStatus(CommissionDue.Status.PROOF_UPLOADED);
        c.setRejectReason(null);
        c.setRejectedAt(null);
        notifications.notifyAdmins(NotificationType.ADMIN_COMMISSION_TO_CONFIRM,
                Map.of("requestId", p.getRequestId(), "amount", c.getAmount(), "link", "/admin/payments"));
        return toView(c);
    }

    // ------------------------------------------------------------------ admin

    public List<PaymentView> adminSearch(Payment.Status status, PayoutMode mode, int page, int size) {
        return payments.search(status, mode, PageRequest.of(page, Math.min(size, 100))).stream()
                .map(p -> toView(p, requests.getVisible(p.getRequestId(), Actor.SYSTEM), ActorType.ADMIN)).toList();
    }

    /** Via-platform: money arrived on the platform's InstaPay. */
    @Transactional
    public PaymentView adminConfirm(Long adminId, Long paymentId) {
        Payment p = payments.findForUpdate(paymentId).orElseThrow(() -> ApiException.notFound("Payment"));
        if (p.getMode() != PayoutMode.PLATFORM) throw ApiException.conflict("DIRECT_PAYMENT", "Direct payments are confirmed by the referrer");
        if (p.getStatus() != Payment.Status.DUE && p.getStatus() != Payment.Status.MARKED_PAID) {
            throw ApiException.conflict("PAYMENT_ALREADY_CONFIRMED", "Already confirmed");
        }
        ReferralRequest r = requests.getVisible(p.getRequestId(), Actor.admin(adminId));
        confirm(p, r, adminId, Actor.admin(adminId));
        audit.log(adminId, "PAYMENT_CONFIRM", "payment", paymentId, Map.of("amount", p.getAmount()));
        return toView(p, r, ActorType.ADMIN);
    }

    /** Via-platform: admin sent the referrer their share. */
    @Transactional
    public PaymentView adminMarkPayout(Long adminId, Long paymentId, String reference) {
        if (reference == null || reference.isBlank()) throw ApiException.badRequest("REFERENCE_REQUIRED", "Transfer reference is required");
        Payment p = payments.findForUpdate(paymentId).orElseThrow(() -> ApiException.notFound("Payment"));
        if (p.getMode() != PayoutMode.PLATFORM || p.getStatus() != Payment.Status.CONFIRMED) {
            throw ApiException.conflict("PAYOUT_NOT_PENDING", "No payout pending for this payment");
        }
        p.setStatus(Payment.Status.PAYOUT_SENT);
        p.setPayoutReference(reference.trim());
        p.setPayoutAt(Instant.now(clock));
        notifications.notify(p.getPayeeId(), NotificationType.PAYOUT_SENT, Map.of("requestId", p.getRequestId(),
                "amount", p.referrerNet(), "reference", p.getPayoutReference(), "link", "/requests/" + p.getRequestId()));
        audit.log(adminId, "PAYOUT_SENT", "payment", paymentId, Map.of("net", p.referrerNet(), "reference", reference));
        return toView(p, requests.getVisible(p.getRequestId(), Actor.admin(adminId)), ActorType.ADMIN);
    }

    public List<CommissionView> adminCommissions(CommissionDue.Status status) {
        return commissions.findByStatusOrderByCreatedAtAsc(status).stream().map(this::toView).toList();
    }

    @Transactional
    public CommissionView adminConfirmCommission(Long adminId, Long commissionId) {
        CommissionDue c = commissions.findForUpdate(commissionId).orElseThrow(() -> ApiException.notFound("Commission"));
        if (c.getStatus() == CommissionDue.Status.CONFIRMED) throw ApiException.conflict("ALREADY_CONFIRMED", "Already confirmed");
        c.setStatus(CommissionDue.Status.CONFIRMED);
        c.setConfirmedBy(adminId);
        c.setConfirmedAt(Instant.now(clock));
        notifications.notify(c.getReferrerId(), NotificationType.COMMISSION_CONFIRMED,
                Map.of("amount", c.getAmount(), "link", "/referrer/commissions"));
        audit.log(adminId, "COMMISSION_CONFIRM", "commission_due", commissionId, Map.of("amount", c.getAmount()));
        return toView(c);
    }

    /**
     * The proof doesn't hold up (wrong amount, unreadable, not sent to us): the referrer can't post or join jobs again
     * until they upload a new one. Waiting for review never blocks them; only a rejected proof does.
     */
    @Transactional
    public CommissionView adminRejectCommission(Long adminId, Long commissionId, String reason) {
        String why = reason == null ? "" : reason.trim();
        if (why.isEmpty()) throw ApiException.badRequest("REASON_REQUIRED", "Say what is wrong with the proof");
        CommissionDue c = commissions.findForUpdate(commissionId).orElseThrow(() -> ApiException.notFound("Commission"));
        if (c.getStatus() != CommissionDue.Status.PROOF_UPLOADED) {
            throw ApiException.conflict("NO_PROOF_TO_REJECT", "There is no proof waiting for review");
        }
        c.setStatus(CommissionDue.Status.PROOF_REJECTED);
        c.setRejectReason(why.length() > 500 ? why.substring(0, 500) : why);
        c.setRejectedAt(Instant.now(clock));
        notifications.notify(c.getReferrerId(), NotificationType.COMMISSION_PROOF_REJECTED,
                Map.of("amount", c.getAmount(), "reason", c.getRejectReason(), "link", "/referrer/commissions"));
        audit.log(adminId, "COMMISSION_REJECT", "commission_due", commissionId, Map.of("reason", c.getRejectReason()));
        return toView(c);
    }

    // ------------------------------------------------------------------ jobs

    /** Automatic reminders on configured days after the payment became due (default 1, 3, 7). */
    @Transactional
    public int sendScheduledReminders() {
        List<Integer> days = settings.getIntList(SettingKey.PAYMENT_REMINDER_DAYS);
        LocalDate today = LocalDate.now(clock.withZone(TimeConfig.CAIRO));
        Instant now = Instant.now(clock);
        int sent = 0;
        for (Payment p : payments.findByStatus(Payment.Status.DUE)) {
            // the request ended another way (an admin closed it over a report): nothing to remind about
            if (requests.getVisible(p.getRequestId(), Actor.SYSTEM).getStatus() != RequestStatus.INTERVIEW_SCHEDULED) continue;
            long day = ChronoUnit.DAYS.between(p.getDueAt().atZone(TimeConfig.CAIRO).toLocalDate(), today);
            boolean alreadyToday = p.getLastReminderAt() != null
                    && p.getLastReminderAt().atZone(TimeConfig.CAIRO).toLocalDate().equals(today);
            if (days.contains((int) day) && !alreadyToday) {
                sendReminder(p, p.getPayerId(), now);
                sent++;
            }
        }
        return sent;
    }

    @Transactional
    public int notifyOverdueCommissions() {
        List<CommissionDue> list = commissions.findByStatusAndDueAtBeforeAndOverdueNotifiedFalse(CommissionDue.Status.PENDING, Instant.now(clock));
        for (CommissionDue c : list) {
            c.setOverdueNotified(true);
            notifications.notify(c.getReferrerId(), NotificationType.COMMISSION_OVERDUE,
                    Map.of("amount", c.getAmount(), "link", "/referrer/commissions"));
        }
        return list.size();
    }

    // ------------------------------------------------------------------ helpers

    private void confirm(Payment p, ReferralRequest r, Long confirmerId, Actor actor) {
        if (r.getStatus() != RequestStatus.INTERVIEW_SCHEDULED) {
            throw ApiException.conflict("INVALID_TRANSITION", "The request is not waiting for payment");
        }
        requests.completePayment(r.getId(), actor);
        p.setStatus(Payment.Status.CONFIRMED);
        p.setConfirmedBy(confirmerId);
        p.setConfirmedAt(Instant.now(clock));
        notifications.notify(r.getCandidateId(), NotificationType.PAYMENT_CONFIRMED,
                Map.of("requestId", r.getId(), "link", "/requests/" + r.getId()));
        if (actor.type() == ActorType.ADMIN) {
            notifications.notify(r.getReferrerId(), NotificationType.PAYMENT_CONFIRMED, Map.of("requestId", r.getId(),
                    "amount", p.referrerNet(), "link", "/requests/" + r.getId()));
        }
    }

    private void sendReminder(Payment p, Long candidateId, Instant now) {
        p.setLastReminderAt(now);
        p.setReminderCount(p.getReminderCount() + 1);
        notifications.notify(candidateId, NotificationType.PAYMENT_REMINDER,
                Map.of("requestId", p.getRequestId(), "amount", p.getAmount(), "link", "/requests/" + p.getRequestId()));
    }

    private Payment lock(Long requestId) {
        return payments.findByRequestIdForUpdate(requestId).orElseThrow(() -> ApiException.notFound("Payment"));
    }

    private PaymentView toView(Payment p, ReferralRequest r, ActorType viewer) {
        boolean candidate = viewer == ActorType.CANDIDATE;
        boolean admin = viewer == ActorType.ADMIN;
        PaymentInstructions how = null;
        if ((candidate || admin) && p.getStatus() == Payment.Status.DUE || candidate && p.getStatus() == Payment.Status.MARKED_PAID) {
            ReferrerProfile ref = referrers.findById(r.getReferrerId()).orElseThrow();
            how = provider.instructionsFor(p, ref);
        }
        return new PaymentView(p.getId(), p.getRequestId(), p.getMode(), p.getStatus(), p.getAmount(),
                candidate ? null : p.getCommissionPct(), candidate ? null : p.getCommissionAmount(),
                candidate ? null : p.referrerNet(), how, candidate ? null : p.getPayoutReference(), p.getDueAt(),
                p.getPaidMarkedAt(), p.getConfirmedAt(), p.getPayoutAt());
    }

    private CommissionView toView(CommissionDue c) {
        Long requestId = payments.findById(c.getPaymentId()).map(Payment::getRequestId).orElse(null);
        boolean overdue = c.getStatus() == CommissionDue.Status.PENDING && c.getDueAt().isBefore(Instant.now(clock));
        return new CommissionView(c.getId(), c.getPaymentId(), requestId, c.getAmount(), c.getStatus(), c.getDueAt(),
                overdue, c.getProofFileId(), c.getCreatedAt(),
                c.getStatus() == CommissionDue.Status.PROOF_REJECTED ? c.getRejectReason() : null,
                c.getStatus() == CommissionDue.Status.PENDING || c.getStatus() == CommissionDue.Status.PROOF_REJECTED
                        ? provider.platformInstructions() : null);
    }
}
