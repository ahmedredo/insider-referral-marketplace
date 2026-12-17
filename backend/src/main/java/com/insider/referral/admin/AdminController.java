package com.insider.referral.admin;

import java.math.BigDecimal;
import java.util.EnumSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.data.domain.Page;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.admin.UserAdminService.AdminUserDto;
import com.insider.referral.opportunity.OpportunityRepository;
import com.insider.referral.payment.CommissionDue;
import com.insider.referral.payment.CommissionDueRepository;
import com.insider.referral.payment.Payment;
import com.insider.referral.payment.PaymentRepository;
import com.insider.referral.report.Report;
import com.insider.referral.report.ReportRepository;
import com.insider.referral.request.ReferralRequestRepository;
import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.user.AdminAccessService;
import com.insider.referral.user.AdminAccessService.CreateInvite;
import com.insider.referral.user.AdminAccessService.InviteDto;
import com.insider.referral.user.BlacklistEntry;
import com.insider.referral.user.BlacklistRepository;
import com.insider.referral.user.Role;
import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;
import com.insider.referral.verification.VerificationRequest;
import com.insider.referral.verification.VerificationRequestRepository;

/** Admin panel endpoints for users, blacklist and stats (spec 11). All under /api/v1/admin → ADMIN only. */
@RestController
@RequestMapping("/api/v1/admin")
public class AdminController {
    public record BlockBody(String reason) {}

    public record Stats(Map<String, Map<String, Long>> users, Map<String, Long> opportunities, Map<String, Long> requests,
                        BigDecimal gmv, BigDecimal revenueCollected, BigDecimal commissionOutstanding,
                        long openReports, long pendingVerifications,
                        // the admin's to-do list: each is a queue on one admin page
                        long accountsToReview, long paymentsToConfirm, long payoutsToSend, long proofsToCheck,
                        long openFeedback) {}

    private final UserAdminService users;
    private final UserRepository userRepo;
    private final BlacklistRepository blacklist;
    private final OpportunityRepository opportunities;
    private final ReferralRequestRepository requests;
    private final PaymentRepository payments;
    private final CommissionDueRepository commissions;
    private final ReportRepository reports;
    private final VerificationRequestRepository verifications;
    private final AdminAccessService adminAccess;
    private final com.insider.referral.feedback.FeedbackRepository feedback;

    public AdminController(UserAdminService users, UserRepository userRepo, BlacklistRepository blacklist,
                           OpportunityRepository opportunities, ReferralRequestRepository requests,
                           PaymentRepository payments, CommissionDueRepository commissions, ReportRepository reports,
                           VerificationRequestRepository verifications, AdminAccessService adminAccess,
                           com.insider.referral.feedback.FeedbackRepository feedback) {
        this.feedback = feedback;
        this.adminAccess = adminAccess;
        this.users = users;
        this.userRepo = userRepo;
        this.blacklist = blacklist;
        this.opportunities = opportunities;
        this.requests = requests;
        this.payments = payments;
        this.commissions = commissions;
        this.reports = reports;
        this.verifications = verifications;
    }

    @GetMapping("/users")
    /**
     * role=CANDIDATE / REFERRER (people holding that role), both=true (holding both), approval=PENDING / APPROVED / REJECTED.
     * Accounts waiting for review come first.
     */
    public Page<AdminUserDto> search(@RequestParam(required = false) String q, @RequestParam(required = false) Role role,
                                     @RequestParam(defaultValue = "false") boolean both,
                                     @RequestParam(required = false) User.Status status,
                                     @RequestParam(required = false) User.Approval approval,
                                     @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "50") int size) {
        return users.search(q, role, both, status, approval, page, size);
    }

    public record RejectAccount(com.insider.referral.user.AccountRejectReason reason, String note) {}

    @PostMapping("/users/{id}/approve")
    public AdminUserDto approve(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return users.approve(me.id(), id);
    }

    @PostMapping("/users/{id}/reject")
    public AdminUserDto reject(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody RejectAccount body) {
        return users.reject(me.id(), id, body.reason(), body.note());
    }

    @GetMapping("/users/{id}")
    public AdminUserDto get(@PathVariable Long id) { return users.get(id); }

    @PostMapping("/users/{id}/block")
    public AdminUserDto block(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody BlockBody body) {
        return users.block(me.id(), id, body.reason());
    }

    @PostMapping("/users/{id}/unblock")
    public AdminUserDto unblock(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return users.unblock(me.id(), id);
    }

    // ---- adding admins: the invited email becomes an admin on its next Google sign-in

    @GetMapping("/admin-invites")
    public List<InviteDto> adminInvites() { return adminAccess.pending(); }

    @PostMapping("/admin-invites")
    @org.springframework.web.bind.annotation.ResponseStatus(org.springframework.http.HttpStatus.CREATED)
    public InviteDto inviteAdmin(@AuthenticationPrincipal AuthPrincipal me, @RequestBody CreateInvite body) {
        return adminAccess.invite(me.id(), body.email());
    }

    @DeleteMapping("/admin-invites/{id}")
    @org.springframework.web.bind.annotation.ResponseStatus(org.springframework.http.HttpStatus.NO_CONTENT)
    public void removeAdminInvite(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        adminAccess.remove(me.id(), id);
    }

    @GetMapping("/blacklist")
    public List<BlacklistEntry> blacklist() { return blacklist.findAllByOrderByCreatedAtDesc(); }

    @GetMapping("/stats")
    public Stats stats() {
        Map<String, Map<String, Long>> byRole = new LinkedHashMap<>();
        for (Object[] row : userRepo.countByRoleAndStatus()) {
            byRole.computeIfAbsent(String.valueOf(row[0]), k -> new LinkedHashMap<>()).put(String.valueOf(row[1]), (Long) row[2]);
        }
        var paidStatuses = EnumSet.of(Payment.Status.CONFIRMED, Payment.Status.PAYOUT_SENT);
        BigDecimal revenue = payments.sumPlatformCommission(paidStatuses).add(commissions.sumAmount(CommissionDue.Status.CONFIRMED));
        BigDecimal outstanding = commissions.sumAmount(CommissionDue.Status.PENDING).add(commissions.sumAmount(CommissionDue.Status.PROOF_UPLOADED))
                .add(commissions.sumAmount(CommissionDue.Status.PROOF_REJECTED));
        return new Stats(byRole, toMap(opportunities.countByStatus()), toMap(requests.countByStatus()),
                payments.sumAmount(paidStatuses), revenue, outstanding, reports.countByStatus(Report.Status.OPEN),
                verifications.countByStatus(VerificationRequest.Status.PENDING),
                userRepo.countByApprovalStatusAndRoleNot(com.insider.referral.user.User.Approval.PENDING, com.insider.referral.user.Role.ADMIN),
                payments.countByStatusAndMode(Payment.Status.MARKED_PAID, com.insider.referral.profile.ReferrerProfile.PayoutMode.PLATFORM),
                payments.countByStatusAndMode(Payment.Status.CONFIRMED, com.insider.referral.profile.ReferrerProfile.PayoutMode.PLATFORM),
                commissions.countByStatus(CommissionDue.Status.PROOF_UPLOADED),
                feedback.countByStatus(com.insider.referral.feedback.Feedback.Status.OPEN));
    }

    private static Map<String, Long> toMap(List<Object[]> rows) {
        Map<String, Long> m = new LinkedHashMap<>();
        for (Object[] r : rows) m.put(String.valueOf(r[0]), (Long) r[1]);
        return m;
    }
}
