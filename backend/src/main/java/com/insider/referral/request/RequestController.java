package com.insider.referral.request;

import java.util.EnumSet;
import java.util.List;

import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.request.RequestDtos.*;
import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.user.Role;

import jakarta.validation.Valid;

@RestController
@RequestMapping("/api/v1")
public class RequestController {
    public record NoteBody(String note) {}

    private final ReferralRequestService service;
    private final ReferralRequestRepository requests;
    private final RequestPresenter presenter;
    private final ProofService proofs;
    private final RequestActors actors;
    private final RequestDeadlines deadlines;
    private final StatusChecks statusChecks;
    @org.springframework.beans.factory.annotation.Autowired
    private com.insider.referral.opportunity.OpportunityService opportunities;

    public RequestController(ReferralRequestService service, ReferralRequestRepository requests, RequestPresenter presenter,
                             ProofService proofs, RequestActors actors, RequestDeadlines deadlines, StatusChecks statusChecks) {
        this.deadlines = deadlines;
        this.statusChecks = statusChecks;
        this.proofs = proofs;
        this.actors = actors;
        this.service = service;
        this.requests = requests;
        this.presenter = presenter;
    }


    @PostMapping("/requests")
    @PreAuthorize("hasRole('CANDIDATE')")
    @ResponseStatus(HttpStatus.CREATED)
    public RequestView create(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody CreateRequest body) {
        return presenter.present(service.create(me.id(), body), Actor.candidate(me.id()));
    }

    /**
     * {@code as=CANDIDATE}: requests I made. {@code as=REFERRER}: requests I received, optionally filtered by status.
     * Without {@code as}, the caller's default role. Someone with both roles uses both lists from one login.
     */
    @GetMapping("/requests")
    public List<RequestView> list(@AuthenticationPrincipal AuthPrincipal me,
                                  @RequestParam(required = false) Role as,
                                  @RequestParam(required = false) List<RequestStatus> status,
                                  @RequestParam(defaultValue = "0") int page,
                                  @RequestParam(defaultValue = "20") int size) {
        var pageable = PageRequest.of(page, Math.min(size, 100));
        Actor a = actors.forSide(me, as);
        var result = switch (a.type()) {
            case CANDIDATE -> requests.findByCandidateIdOrderByCreatedAtDesc(me.id(), pageable);
            case REFERRER -> status == null || status.isEmpty()
                    ? requests.findByReferrerIdOrderByCreatedAtDesc(me.id(), pageable)
                    : requests.findByReferrerIdAndStatusInOrderByCreatedAtDesc(me.id(), EnumSet.copyOf(status), pageable);
            default -> requests.findAll(pageable);
        };
        return result.stream().map(r -> presenter.present(r, a)).toList();
    }

    @GetMapping("/requests/{id}")
    public RequestView get(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return presenter.present(service.getVisible(id, actors.forRequest(me, id)), actors.forRequest(me, id));
    }

    @GetMapping("/requests/{id}/history")
    public List<HistoryEntry> history(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return service.history(id, actors.forRequest(me, id));
    }

    @PostMapping("/requests/{id}/open")
    @PreAuthorize("hasRole('REFERRER')")
    public RequestView open(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return presenter.present(service.open(me.id(), id), actors.forRequest(me, id));
    }

    @PostMapping("/requests/{id}/accept")
    @PreAuthorize("hasRole('REFERRER')")
    public RequestView accept(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return presenter.present(service.accept(me.id(), id), actors.forRequest(me, id));
    }

    @PostMapping("/requests/{id}/reject")
    @PreAuthorize("hasRole('REFERRER')")
    public RequestView reject(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @Valid @RequestBody RejectRequest body) {
        return presenter.present(service.reject(me.id(), id, body), actors.forRequest(me, id));
    }

    @PostMapping("/requests/{id}/referred")
    @PreAuthorize("hasRole('REFERRER')")
    public RequestView referred(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                @RequestBody(required = false) ProofBody body) {
        return presenter.present(service.markReferred(me.id(), id, body == null ? null : body.proofFileId()), actors.forRequest(me, id));
    }

    /** The referrer's answer to "Still planning to refer?" / "Any news from HR?": yes, more time. */
    @PostMapping("/requests/{id}/extend")
    @PreAuthorize("hasRole('REFERRER')")
    public RequestView extend(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return presenter.present(deadlines.extend(me.id(), id), actors.forRequest(me, id));
    }

    /** "I can't refer them" on an accepted request. */
    @PostMapping("/requests/{id}/cannot-refer")
    @PreAuthorize("hasRole('REFERRER')")
    public RequestView cannotRefer(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return presenter.present(service.cannotRefer(me.id(), id), actors.forRequest(me, id));
    }

    public record ProofBody(Long proofFileId) {}

    public record AddProof(@jakarta.validation.constraints.NotNull Proof.Type type,
                           @jakarta.validation.constraints.NotNull Long fileId) {}

    @GetMapping("/requests/{id}/proofs")
    public List<ProofService.ProofDto> proofs(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return proofs.list(actors.forRequest(me, id), id);
    }

    @PostMapping("/requests/{id}/proofs")
    @PreAuthorize("hasAnyRole('CANDIDATE','REFERRER')")
    @ResponseStatus(HttpStatus.CREATED)
    public ProofService.ProofDto addProof(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                          @Valid @RequestBody AddProof body) {
        return proofs.add(actors.forRequest(me, id), id, body.type(), body.fileId());
    }

    @PostMapping("/requests/{id}/interview")
    @PreAuthorize("hasAnyRole('CANDIDATE','REFERRER')")
    public RequestView interview(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return presenter.present(service.markInterview(actors.forRequest(me, id), id), actors.forRequest(me, id));
    }

    public record StatusCheckAnswer(StatusChecks.Answer answer) {}

    /** The job seeker answers "Any news from the company?": INTERVIEW, NOT_YET or REJECTED. */
    @PostMapping("/requests/{id}/status-check")
    @PreAuthorize("hasRole('CANDIDATE')")
    public RequestView answerStatusCheck(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                         @RequestBody StatusCheckAnswer body) {
        return presenter.present(statusChecks.answer(me.id(), id, body == null ? null : body.answer()), actors.forRequest(me, id));
    }

    @PostMapping("/requests/{id}/interview/confirm")
    @PreAuthorize("hasRole('CANDIDATE')")
    public RequestView confirmInterview(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        return presenter.present(service.confirmInterview(me.id(), id), actors.forRequest(me, id));
    }

    @PostMapping("/offers/{offerId}/clear")
    @PreAuthorize("hasRole('REFERRER')")
    public ClearResult clear(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long offerId) {
        ClearResult r = service.clearOffer(me.id(), offerId);
        var after = opportunities.afterOfferCleared(offerId);      // last one referring: the post goes
        return new ClearResult(r.offerId(), r.closedRequests(), after.postRemoved(), after.othersReferring());
    }
}
