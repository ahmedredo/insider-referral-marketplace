package com.insider.referral.payment;

import java.util.List;

import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.payment.PaymentService.CommissionView;
import com.insider.referral.payment.PaymentService.PaymentView;
import com.insider.referral.profile.ReferrerProfile.PayoutMode;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.security.AuthPrincipal;

@RestController
@RequestMapping("/api/v1")
public class PaymentController {
    public record FileBody(Long fileId) {}
    public record PayoutBody(String reference) {}

    private final PaymentService payments;

    private final com.insider.referral.request.RequestActors actors;

    public PaymentController(PaymentService payments, com.insider.referral.request.RequestActors actors) {
        this.payments = payments;
        this.actors = actors;
    }


    @GetMapping("/requests/{id}/payment")
    public PaymentView get(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return payments.view(actors.forRequest(me, id), id);
    }

    @PostMapping("/requests/{id}/payment/mark-paid")
    @PreAuthorize("hasRole('CANDIDATE')")
    public PaymentView markPaid(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody FileBody body) {
        return payments.markPaid(me.id(), id, body.fileId());
    }

    @PostMapping("/requests/{id}/payment/confirm")
    @PreAuthorize("hasRole('REFERRER')")
    public PaymentView confirm(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return payments.confirmByReferrer(me.id(), id);
    }

    @PostMapping("/requests/{id}/payment/remind")
    @PreAuthorize("hasRole('REFERRER')")
    public PaymentView remind(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return payments.remind(me.id(), id);
    }

    @GetMapping("/referrer/commissions")
    @PreAuthorize("hasRole('REFERRER')")
    public List<CommissionView> myCommissions(@AuthenticationPrincipal AuthPrincipal me) {
        return payments.myCommissions(me.id());
    }

    @PostMapping("/referrer/commissions/{id}/proof")
    @PreAuthorize("hasRole('REFERRER')")
    public CommissionView commissionProof(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody FileBody body) {
        return payments.uploadCommissionProof(me.id(), id, body.fileId());
    }

    // ---- admin ----

    @GetMapping("/admin/payments")
    public List<PaymentView> adminPayments(@RequestParam(required = false) Payment.Status status,
                                           @RequestParam(required = false) PayoutMode mode,
                                           @RequestParam(defaultValue = "0") int page,
                                           @RequestParam(defaultValue = "50") int size) {
        return payments.adminSearch(status, mode, page, size);
    }

    @PostMapping("/admin/payments/{id}/confirm")
    public PaymentView adminConfirm(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return payments.adminConfirm(me.id(), id);
    }

    @PostMapping("/admin/payments/{id}/payout")
    public PaymentView adminPayout(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody PayoutBody body) {
        return payments.adminMarkPayout(me.id(), id, body.reference());
    }

    @GetMapping("/admin/commissions")
    public List<CommissionView> adminCommissions(@RequestParam(defaultValue = "PROOF_UPLOADED") CommissionDue.Status status) {
        return payments.adminCommissions(status);
    }

    public record RejectBody(String reason) {}

    @PostMapping("/admin/commissions/{id}/reject")
    public CommissionView adminRejectCommission(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                                @RequestBody RejectBody body) {
        return payments.adminRejectCommission(me.id(), id, body == null ? null : body.reason());
    }

    @PostMapping("/admin/commissions/{id}/confirm")
    public CommissionView adminConfirmCommission(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return payments.adminConfirmCommission(me.id(), id);
    }
}
