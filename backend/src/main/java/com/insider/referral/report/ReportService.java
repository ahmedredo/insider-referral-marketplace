package com.insider.referral.report;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;

import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.admin.UserAdminService;
import com.insider.referral.chat.ChatService;
import com.insider.referral.common.ApiException;
import com.insider.referral.common.AuditService;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.file.FileService;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.request.ActorType;
import com.insider.referral.request.ProofService;
import com.insider.referral.request.ReferralRequest;
import com.insider.referral.request.ReferralRequestService;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.request.RequestDtos.HistoryEntry;
import com.insider.referral.request.RequestDtos.RequestView;
import com.insider.referral.request.RequestPresenter;
import com.insider.referral.request.RequestStatus;

/**
 * Spec 7: either party reports the other from a request; the request gets the DISPUTED flag;
 * an admin reviews timeline, chat and proofs, then dismisses or acts (block, close without payment).
 */
@Service
public class ReportService {
    public record CreateReport(Report.Reason reason, String description, List<Long> attachmentFileIds) {}

    public enum Action { DISMISS, BLOCK_REPORTED, BLOCK_REPORTER, CONFIRM_INTERVIEW, CLOSE_WITHOUT_PAYMENT }

    public record Resolve(Action action, String resolution) {}

    public record ReportDto(Long id, Long requestId, ActorType reporterRole, Report.Reason reason, String description,
                            Report.Status status, String resolution, List<Long> attachmentFileIds,
                            Instant createdAt, Instant resolvedAt) {}

    /** Everything an admin needs to decide (spec 11). */
    public record ReportCase(ReportDto report, Long reporterId, Long reportedId, RequestView request,
                             List<HistoryEntry> history, List<ChatService.ChatMessageDto> chat,
                             List<ProofService.ProofDto> proofs) {}

    private final ReportRepository reports;
    private final ReferralRequestService requests;
    private final RequestPresenter presenter;
    private final ChatService chat;
    private final ProofService proofs;
    private final FileService files;
    private final UserAdminService users;
    private final NotificationService notifications;
    private final AuditService audit;
    private final RateLimiter rateLimiter;
    private final Clock clock;

    public ReportService(ReportRepository reports, ReferralRequestService requests, RequestPresenter presenter,
                         ChatService chat, ProofService proofs, FileService files, UserAdminService users,
                         NotificationService notifications, AuditService audit, RateLimiter rateLimiter, Clock clock) {
        this.reports = reports;
        this.requests = requests;
        this.presenter = presenter;
        this.chat = chat;
        this.proofs = proofs;
        this.files = files;
        this.users = users;
        this.notifications = notifications;
        this.audit = audit;
        this.rateLimiter = rateLimiter;
        this.clock = clock;
    }

    @Transactional
    public ReportDto create(Actor actor, Long requestId, CreateReport body) {
        if (body.reason() == null) throw ApiException.badRequest("REASON_REQUIRED", "Pick a reason");
        if (body.reason() == Report.Reason.INTERVIEW_DISPUTE) {
            throw ApiException.badRequest("USE_DISPUTE_ENDPOINT", "Dispute an interview claim from the request page");
        }
        ReferralRequest r = requests.getVisible(requestId, actor);
        // Reports are about the deal itself, so only from ACCEPTED onward (spec 6.2).
        if (r.getPayoutMode() == null) throw ApiException.conflict("REPORT_NOT_APPLICABLE", "You can report once the request was accepted");
        if (body.description() == null || body.description().isBlank()) {
            throw ApiException.badRequest("DESCRIPTION_REQUIRED", "Describe what happened");
        }
        rateLimiter.check("report:" + actor.userId(), 5, Duration.ofDays(1));
        if (reports.existsByRequestIdAndReporterIdAndStatus(requestId, actor.userId(), Report.Status.OPEN)) {
            throw ApiException.conflict("REPORT_ALREADY_OPEN", "You already have an open report on this request");
        }
        Report rep = save(r, actor, body.reason(), body.description().trim(), body.attachmentFileIds());
        return toDto(rep, r);
    }

    /** Candidate says the referrer's interview claim is false (spec 6.7): stops the auto-confirm and opens a case. */
    @Transactional
    public ReportDto disputeInterview(Long candidateId, Long requestId, String description) {
        ReferralRequest r = requests.disputeInterview(candidateId, requestId);
        Report rep = save(r, Actor.candidate(candidateId), Report.Reason.INTERVIEW_DISPUTE,
                description == null || description.isBlank() ? null : description.trim(), List.of());
        return toDto(rep, r);
    }

    private Report save(ReferralRequest r, Actor actor, Report.Reason reason, String description, List<Long> attachments) {
        List<Long> fileIds = attachments == null ? List.of() : attachments;
        if (fileIds.size() > 10) throw ApiException.badRequest("TOO_MANY_FILES", "At most 10 attachments");
        for (Long id : fileIds) {
            files.requireOwnedAny(id, actor.userId());   // only your own files
        }
        Report rep = new Report();
        rep.setRequestId(r.getId());
        rep.setReporterId(actor.userId());
        rep.setReportedId(actor.userId().equals(r.getCandidateId()) ? r.getReferrerId() : r.getCandidateId());
        rep.setReason(reason);
        rep.setDescription(description);
        rep.setAttachmentFileIds(new java.util.ArrayList<>(fileIds));
        rep.setCreatedAt(Instant.now(clock));
        reports.save(rep);
        requests.setDisputed(r.getId(), true);
        notifications.notifyAdmins(NotificationType.ADMIN_NEW_REPORT,
                Map.of("requestId", r.getId(), "reason", reason.name(), "link", "/admin/reports"));
        notifications.notify(rep.getReportedId(), NotificationType.REPORT_OPENED,
                Map.of("requestId", r.getId(), "link", "/requests/" + r.getId()));
        return rep;
    }

    // ------------------------------------------------------------------ admin

    public List<ReportDto> queue(Report.Status status, int page, int size) {
        return reports.findByStatusOrderByCreatedAtAsc(status, PageRequest.of(page, Math.min(size, 100))).stream()
                .map(rep -> toDto(rep, requests.getVisible(rep.getRequestId(), Actor.SYSTEM))).toList();
    }

    public ReportCase caseFile(Long adminId, Long reportId) {
        Report rep = reports.findById(reportId).orElseThrow(() -> ApiException.notFound("Report"));
        Actor admin = Actor.admin(adminId);
        ReferralRequest r = requests.getVisible(rep.getRequestId(), admin);
        return new ReportCase(toDto(rep, r), rep.getReporterId(), rep.getReportedId(), presenter.present(r, admin),
                requests.history(r.getId(), admin), chat.list(admin, r.getId(), null), proofs.list(admin, r.getId()));
    }

    @Transactional
    public ReportDto resolve(Long adminId, Long reportId, Resolve body) {
        if (body.action() == null) throw ApiException.badRequest("ACTION_REQUIRED", "Pick an action");
        Report rep = reports.findById(reportId).orElseThrow(() -> ApiException.notFound("Report"));
        if (rep.getStatus() != Report.Status.OPEN) throw ApiException.conflict("ALREADY_RESOLVED", "Already resolved");
        ReferralRequest r = requests.getVisible(rep.getRequestId(), Actor.admin(adminId));
        String note = body.resolution() == null ? null : body.resolution().trim();
        // An interview dispute has to be settled: either the interview happened (payment is due) or it didn't (closed).
        // Dismissing it would leave the request at the interview step with no payment and the seeker's points on hold.
        if (body.action() == Action.DISMISS && rep.getReason() == Report.Reason.INTERVIEW_DISPUTE
                && r.getStatus() == RequestStatus.INTERVIEW_SCHEDULED) {
            throw ApiException.conflict("DISPUTE_NEEDS_DECISION",
                    "Decide whether the interview happened: confirm it (payment is due) or close the request (nothing to pay)");
        }

        switch (body.action()) {
            case DISMISS -> { }
            case BLOCK_REPORTED -> {
                // the request ends first (Completed / Cancelled), before blocking closes the person's other requests
                requests.adminCloseAfterReport(adminId, r.getId(), rep.getReportedId().equals(r.getCandidateId()), note);
                users.block(adminId, rep.getReportedId(), note == null ? "Report #" + reportId : note);
            }
            case BLOCK_REPORTER -> {
                requests.adminCloseAfterReport(adminId, r.getId(), rep.getReporterId().equals(r.getCandidateId()), note);
                users.block(adminId, rep.getReporterId(), note == null ? "False report #" + reportId : note);
            }
            case CONFIRM_INTERVIEW -> requests.adminConfirmInterview(adminId, r.getId());
            case CLOSE_WITHOUT_PAYMENT -> requests.adminCloseWithoutPayment(adminId, r.getId(), note);
        }
        rep.setStatus(body.action() == Action.DISMISS ? Report.Status.DISMISSED : Report.Status.ACTION_TAKEN);
        rep.setResolution(note);
        rep.setAdminId(adminId);
        rep.setResolvedAt(Instant.now(clock));
        reports.flush();
        if (!reports.existsByRequestIdAndStatus(r.getId(), Report.Status.OPEN)) requests.setDisputed(r.getId(), false);

        Map<String, Object> payload = Map.of("reportId", reportId, "requestId", r.getId(), "outcome", body.action().name(),
                "link", "/requests/" + r.getId());
        notifications.notify(rep.getReporterId(), NotificationType.REPORT_OUTCOME, payload);
        notifications.notify(rep.getReportedId(), NotificationType.REPORT_OUTCOME, payload);
        audit.log(adminId, "REPORT_RESOLVE", "report", reportId,
                Map.of("action", body.action().name(), "resolution", note == null ? "" : note));
        return toDto(rep, r);
    }

    private static ReportDto toDto(Report rep, ReferralRequest r) {
        ActorType role = rep.getReporterId().equals(r.getCandidateId()) ? ActorType.CANDIDATE : ActorType.REFERRER;
        return new ReportDto(rep.getId(), rep.getRequestId(), role, rep.getReason(), rep.getDescription(), rep.getStatus(),
                rep.getResolution(), List.copyOf(rep.getAttachmentFileIds()), rep.getCreatedAt(), rep.getResolvedAt());
    }
}
