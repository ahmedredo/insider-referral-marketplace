package com.insider.referral.request;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

import org.springframework.context.ApplicationEventPublisher;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.file.FileService;
import com.insider.referral.file.StoredFile;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.opportunity.Opportunity;
import com.insider.referral.opportunity.OpportunityRepository;
import com.insider.referral.opportunity.ReferrerOffer;
import com.insider.referral.opportunity.ReferrerOfferRepository;
import com.insider.referral.profile.CandidateCv;
import com.insider.referral.profile.CandidateCvRepository;
import com.insider.referral.profile.CandidateProfile;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.profile.Guards;
import com.insider.referral.profile.ReferrerProfile;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.request.RequestDtos.*;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;
import com.insider.referral.user.Normalizers;
import com.insider.referral.user.User;

/**
 * Referral request lifecycle (spec 6). All transitions go through {@link #apply}, which consults
 * {@link RequestStateMachine}, checks the actor owns the request, writes history
 * and notifies the other party.
 */
@Service
public class ReferralRequestService {

    /** Who is acting. {@code userId} is null for SYSTEM. */
    public record Actor(ActorType type, Long userId) {
        public static final Actor SYSTEM = new Actor(ActorType.SYSTEM, null);
        public static Actor candidate(Long id) { return new Actor(ActorType.CANDIDATE, id); }
        public static Actor referrer(Long id) { return new Actor(ActorType.REFERRER, id); }
        public static Actor admin(Long id) { return new Actor(ActorType.ADMIN, id); }
    }

    public static final String REASON_CAPACITY_REACHED = "CAPACITY_REACHED";
    public static final String REASON_NO_RESPONSE = "NO_RESPONSE";
    public static final String REASON_CANNOT_REFER = "CANNOT_REFER";
    /** The job seeker answered "Any news?" with "I was rejected". */
    public static final String REASON_SEEKER_REJECTED = "SEEKER_REJECTED";
    public static final String REASON_OFFER_DELETED = "OFFER_DELETED";
    public static final String REASON_OPPORTUNITY_DELETED = "OPPORTUNITY_DELETED";

    private final ReferralRequestRepository requests;
    private final RequestStatusHistoryRepository history;
    private final ReferrerOfferRepository offers;
    private final OpportunityRepository opportunities;
    private final CandidateProfileRepository candidates;
    private final ReferrerProfileRepository referrers;
    private final PointsService points;
    private final FileService files;
    private final NotificationService notifications;
    private final SettingsService settings;
    private final Guards guards;
    private final RateLimiter rateLimiter;
    private final Clock clock;
    private final ProofService proofs;
    private final CommissionGate commissionGate;
    private final ApplicationEventPublisher events;

    /** Published when payment becomes due (spec 6.7); the payment module creates the payment record. */
    public record PaymentDueEvent(Long requestId) {}

    /** Implemented by the payment module: referrers with overdue commission can't accept (spec 8). */
    public interface CommissionGate {
        boolean hasOverdueCommission(Long referrerId);

        /** A commission with no payment proof yet: the referrer can't post or join opportunities until they send it. */
        default boolean hasUnpaidCommission(Long referrerId) { return false; }

        /** An admin rejected a commission proof: no posting or joining until a new proof is uploaded. */
        default boolean hasRejectedCommissionProof(Long referrerId) { return false; }
    }

    private final CandidateCvRepository cvs;

    /** The saved CV link to send: the one chosen, or the only one there is. */
    private CandidateCv pickCv(Long candidateId, Long cvId) {
        if (cvId != null) return cvs.findByIdAndUserId(cvId, candidateId).orElseThrow(() -> ApiException.notFound("CV"));
        List<CandidateCv> mine = cvs.findByUserIdOrderByIdAsc(candidateId);
        if (mine.isEmpty()) throw ApiException.badRequest("CV_REQUIRED", "Add a link to your CV first (Profile)");
        if (mine.size() > 1) throw ApiException.badRequest("CV_CHOICE_REQUIRED", "Choose which CV to send");
        return mine.get(0);
    }

    public ReferralRequestService(ReferralRequestRepository requests, RequestStatusHistoryRepository history,
                                  ReferrerOfferRepository offers, OpportunityRepository opportunities,
                                  CandidateProfileRepository candidates, ReferrerProfileRepository referrers,
                                  PointsService points, FileService files, NotificationService notifications,
                                  SettingsService settings, Guards guards, RateLimiter rateLimiter, Clock clock,
                                  ProofService proofs, CommissionGate commissionGate, ApplicationEventPublisher events,
                                  CandidateCvRepository cvs) {
        this.cvs = cvs;
        this.proofs = proofs;
        this.commissionGate = commissionGate;
        this.events = events;
        this.requests = requests;
        this.history = history;
        this.offers = offers;
        this.opportunities = opportunities;
        this.candidates = candidates;
        this.referrers = referrers;
        this.points = points;
        this.files = files;
        this.notifications = notifications;
        this.settings = settings;
        this.guards = guards;
        this.rateLimiter = rateLimiter;
        this.clock = clock;
    }

    // ------------------------------------------------------------------ create

    @Transactional
    public ReferralRequest create(Long candidateId, CreateRequest body) {
        rateLimiter.check("request-create:" + candidateId, 20, Duration.ofHours(1));
        User candidate = guards.requireCandidate(candidateId);

        ReferrerOffer offer = offers.findById(body.offerId()).orElseThrow(() -> ApiException.notFound("Offer"));
        if (offer.getStatus() != ReferrerOffer.Status.OPEN) {
            throw ApiException.conflict("OFFER_CLOSED", "This referrer is not accepting new requests");
        }
        Opportunity opp = opportunities.findById(offer.getOpportunityId()).orElseThrow(() -> ApiException.notFound("Opportunity"));
        if (opp.getStatus() != Opportunity.Status.OPEN) throw ApiException.conflict("OPPORTUNITY_CLOSED", "Opportunity is closed");
        if (opp.getApplicationDeadline() != null
                && opp.getApplicationDeadline().isBefore(java.time.LocalDate.now(clock.withZone(com.insider.referral.common.TimeConfig.CAIRO)))) {
            throw ApiException.conflict("DEADLINE_PASSED", "The deadline for this opportunity has passed");
        }
        if (offer.getReferrerId().equals(candidateId)) {
            throw ApiException.conflict("OWN_OFFER", "You can't request a referral from yourself");
        }
        ReferrerProfile referrer = referrers.findById(offer.getReferrerId()).orElseThrow();
        if (!referrer.isVerified()) throw ApiException.conflict("OFFER_CLOSED", "This referrer is not accepting new requests");

        checkReRequestRules(candidateId, opp.getId(), offer.getId());

        CandidateCv cv = pickCv(candidateId, body.cvId());
        String linkedin = body.linkedinUrl() == null || body.linkedinUrl().isBlank()
                ? candidate.getLinkedinUrl() : Normalizers.linkedin(body.linkedinUrl());
        if (linkedin == null) throw ApiException.badRequest("LINKEDIN_REQUIRED", "Add your LinkedIn profile first");

        Instant now = Instant.now(clock);
        ReferralRequest r = new ReferralRequest();
        r.setOfferId(offer.getId());
        r.setOpportunityId(opp.getId());
        r.setCandidateId(candidateId);
        r.setReferrerId(offer.getReferrerId());
        r.setReferrerAnonymous(referrers.findById(offer.getReferrerId())
                .map(p -> p.getDisplayMode() == com.insider.referral.profile.ReferrerProfile.DisplayMode.ANONYMOUS).orElse(false));
        r.setCvLabel(cv.getLabel());
        r.setCvUrl(cv.getUrl());
        r.setLinkedinUrl(linkedin);
        r.setMessage(body.message());
        r.setPrice(offer.getPrice());
        r.setStatus(RequestStatus.REQUESTED);
        r.setExpiresAt(deadlineFor(RequestStatus.REQUESTED, now));
        r.setCreatedAt(now);
        r.setUpdatedAt(now);
        r.setPointsCharged(points.charge(candidateId));
        requests.saveAndFlush(r); // flush so the partial unique index catches a racing duplicate here

        recordHistory(r, null, RequestStatus.REQUESTED, Actor.candidate(candidateId), null, null);
        notifications.notify(r.getReferrerId(), NotificationType.NEW_REQUEST,
                Map.of("requestId", r.getId(), "opportunityTitle", opp.getTitle(), "link", "/requests/" + r.getId()));
        return r;
    }

    /**
     * Spec 6.1: one active request per opportunity; a new one only after the previous ended for
     * reasons that aren't the candidate's fault, and then to a different referrer.
     */
    void checkReRequestRules(Long candidateId, Long opportunityId, Long offerId) {
        boolean allowAfterRejection = settings.getBool(SettingKey.ALLOW_REREQUEST_AFTER_REJECTION);
        for (ReferralRequest prev : requests.findByCandidateIdAndOpportunityId(candidateId, opportunityId)) {
            RequestStatus s = prev.getStatus();
            if (!s.isTerminal()) {
                throw ApiException.conflict("ACTIVE_REQUEST_EXISTS", "You already have an active request for this opportunity");
            }
            if (s == RequestStatus.REJECTED && !allowAfterRejection) {
                throw ApiException.conflict("REREQUEST_NOT_ALLOWED", "You can't request this opportunity again after a rejection");
            }
            if (s == RequestStatus.NOT_SELECTED || s == RequestStatus.COMPLETED) {
                throw ApiException.conflict("ALREADY_PROCESSED", "You were already referred for this opportunity");
            }
            if (prev.getOfferId().equals(offerId)) {
                throw ApiException.conflict("PICK_ANOTHER_REFERRER", "Pick a different referrer for this opportunity");
            }
        }
    }

    // ------------------------------------------------------------------ referrer actions

    @Transactional
    public ReferralRequest open(Long referrerId, Long requestId) {
        guards.requireVerifiedReferrer(referrerId);
        ReferralRequest r = lockOwned(requestId, Actor.referrer(referrerId));
        if (r.getStatus() == RequestStatus.REQUESTED) apply(r, RequestEvent.OPEN, Actor.referrer(referrerId), null, null);
        return r;
    }

    @Transactional
    public ReferralRequest accept(Long referrerId, Long requestId) {
        ReferrerProfile profile = guards.requireVerifiedReferrer(referrerId);
        Actor actor = Actor.referrer(referrerId);
        ReferralRequest r = lockOwned(requestId, actor);
        ReferrerOffer offer = offers.findForUpdate(r.getOfferId()).orElseThrow();
        if (offer.getAcceptedCount() >= offer.getCapacity()) {
            throw ApiException.conflict("OFFER_FULL", offer.getCapacityMode() == ReferrerOffer.CapacityMode.AT_A_TIME
                    ? "You have as many candidates in progress as your limit; refer one first"
                    : "You reached the number of candidates you offered to take");
        }
        if (commissionGate.hasOverdueCommission(referrerId)) {
            throw ApiException.conflict("COMMISSION_OVERDUE", "Settle your overdue commission before accepting new requests");
        }
        // straight from "requested": one alert for the decision, not a second one for opening it
        if (r.getStatus() == RequestStatus.REQUESTED) apply(r, RequestEvent.OPEN, actor, null, null, false);
        apply(r, RequestEvent.ACCEPT, actor, null, null);
        r.setPayoutMode(profile.getPayoutMode());
        offer.setAcceptedCount(offer.getAcceptedCount() + 1);
        offer.syncCapacityStatus();
        return r;
    }

    @Transactional
    public ReferralRequest reject(Long referrerId, Long requestId, RejectRequest body) {
        guards.requireVerifiedReferrer(referrerId);
        if (body.reason().textRequired() && (body.feedback() == null || body.feedback().isBlank())) {
            throw ApiException.badRequest("FEEDBACK_REQUIRED", "Please explain the reason");
        }
        Actor actor = Actor.referrer(referrerId);
        ReferralRequest r = lockOwned(requestId, actor);
        // straight from "requested": one alert for the decision, not a second one for opening it
        if (r.getStatus() == RequestStatus.REQUESTED) apply(r, RequestEvent.OPEN, actor, null, null, false);
        r.setRejectionReason(body.reason());
        String note = body.feedback() == null || body.feedback().isBlank() ? null
                : com.insider.referral.chat.ContactMasker.mask(body.feedback().strip());
        r.setRejectionFeedback(note);
        apply(r, RequestEvent.REJECT, actor, body.reason().name(), note);
        return r;
    }

    /** "Sent to HR", optionally with a proof (e.g. screenshot of the referral submission). */
    @Transactional
    public ReferralRequest markReferred(Long referrerId, Long requestId, Long proofFileId) {
        guards.requireVerifiedReferrer(referrerId);
        Actor actor = Actor.referrer(referrerId);
        ReferralRequest r = lockOwned(requestId, actor);
        apply(r, RequestEvent.MARK_REFERRED, actor, null, null);
        if (proofFileId != null) proofs.record(r, referrerId, Proof.Type.REFERRAL, proofFileId);
        // "at a time": the referrer's part is done, so a spot opens for the next candidate
        ReferrerOffer offer = offers.findForUpdate(r.getOfferId()).orElseThrow();
        if (offer.getCapacityMode() == ReferrerOffer.CapacityMode.AT_A_TIME) {
            offer.setAcceptedCount(Math.max(0, offer.getAcceptedCount() - 1));
            offer.syncCapacityStatus();
        }
        return r;
    }

    public ReferralRequest markReferred(Long referrerId, Long requestId) { return markReferred(referrerId, requestId, null); }

    /** "I can't refer them": an accepted request closes and its spot on the offer opens again. */
    @Transactional
    public ReferralRequest cannotRefer(Long referrerId, Long requestId) {
        Actor actor = Actor.referrer(referrerId);
        ReferralRequest r = lockOwned(requestId, actor);
        if (r.getStatus() != RequestStatus.ACCEPTED) throw ApiException.conflict("INVALID_TRANSITION", "Only an accepted request can be closed this way");
        ReferrerOffer offer = offers.findForUpdate(r.getOfferId()).orElseThrow();
        offer.setAcceptedCount(Math.max(0, offer.getAcceptedCount() - 1));
        offer.syncCapacityStatus();
        apply(r, RequestEvent.CLEAR, actor, REASON_CANNOT_REFER, null);
        return r;
    }

    // ------------------------------------------------------------------ either side

    /**
     * Spec 6.7: the job seeker says "I got an interview, I'll pay" (confirmed at once), or the referrer says so and the
     * job seeker confirms it or says it didn't happen. Nothing is assumed from silence.
     */
    @Transactional
    public ReferralRequest markInterview(Actor actor, Long requestId) {
        ReferralRequest r = lockOwned(requestId, actor);
        apply(r, RequestEvent.MARK_INTERVIEW, actor, null, null);
        if (actor.type() == ActorType.REFERRER) {
            r.setInterviewClaimedAt(Instant.now(clock));
            // the job seeker has to answer: points stay on hold until they do (no deadline, nothing is assumed)
            notifications.notify(r.getCandidateId(), NotificationType.INTERVIEW_CONFIRM_NEEDED,
                    Map.of("requestId", r.getId(), "link", "/requests/" + r.getId()));
        } else {
            // "I got an interview, get prep tips": the job seeker can message the referrer now, and the referrer is asked to help
            openChatForPrep(r);
            if (!isFree(r)) notifications.notify(r.getReferrerId(), NotificationType.INTERVIEW_PREP,
                    Map.of("requestId", r.getId(), "link", "/requests/" + r.getId()));
            interviewConfirmed(r);
        }
        return r;
    }

    @Transactional
    public ReferralRequest confirmInterview(Long candidateId, Long requestId) {
        ReferralRequest r = lockOwned(requestId, Actor.candidate(candidateId));
        if (r.getStatus() != RequestStatus.INTERVIEW_SCHEDULED || r.getInterviewClaimedAt() == null) {
            throw ApiException.conflict("NOTHING_TO_CONFIRM", "There is no interview waiting for your confirmation");
        }
        r.setInterviewClaimedAt(null);
        recordHistory(r, r.getStatus(), r.getStatus(), Actor.candidate(candidateId), "INTERVIEW_CONFIRMED", null);
        openChatForPrep(r);
        interviewConfirmed(r);
        return r;
    }

    /**
     * Referred to HR and no interview reported within {@link SettingKey#REFERRED_TIMEOUT_DAYS}: closed as
     * "not selected" (nothing to pay). Not while a report on it is open: the admin decides that one.
     */
    @Transactional
    public void closeReferredWithoutInterview(Long requestId) {
        ReferralRequest r = requests.findForUpdate(requestId).orElse(null);
        if (r == null || r.getStatus() != RequestStatus.REFERRED || r.isDisputed()
                || r.getExpiresAt() == null || r.getExpiresAt().isAfter(Instant.now(clock))) {
            return; // changed since it was selected
        }
        apply(r, RequestEvent.MARK_NOT_SELECTED, Actor.SYSTEM, "NO_INTERVIEW_IN_TIME", null);
    }

    /**
     * The job seeker answers "Any news?" with "I was rejected": closed as not selected, nothing to pay. The referrer
     * isn't alerted (they only hear about an interview).
     */
    @Transactional
    public ReferralRequest seekerWasRejected(Long candidateId, Long requestId) {
        Actor actor = Actor.candidate(candidateId);
        ReferralRequest r = lockOwned(requestId, actor);
        if (r.getStatus() != RequestStatus.REFERRED) throw ApiException.conflict("INVALID_TRANSITION", "Only a referred request can end this way");
        apply(r, RequestEvent.MARK_NOT_SELECTED, actor, REASON_SEEKER_REJECTED, null, false);
        return r;
    }

    // ------------------------------------------------------------------ bulk / system

    /**
     * Spec 6.4 CLEAR: "I'm done". Closes REQUESTED/UNDER_REVIEW (and, if configured, ACCEPTED)
     * requests with a neutral reason (points are not given back), and closes the offer. REFERRED+ untouched.
     */
    @Transactional
    public ClearResult clearOffer(Long referrerId, Long offerId) {
        ReferrerOffer offer = offers.findForUpdate(offerId).orElseThrow(() -> ApiException.notFound("Offer"));
        if (!offer.getReferrerId().equals(referrerId)) throw ApiException.forbidden("Not your offer");
        if (offer.getStatus() == ReferrerOffer.Status.DELETED || offer.getStatus() == ReferrerOffer.Status.CLEARED) {
            throw ApiException.conflict("OFFER_CLOSED", "Offer already closed");
        }
        Set<RequestStatus> statuses = EnumSet.of(RequestStatus.REQUESTED, RequestStatus.UNDER_REVIEW);
        if (settings.getBool(SettingKey.CLEAR_INCLUDES_ACCEPTED)) statuses.add(RequestStatus.ACCEPTED);
        int n = closeAll(offer, statuses, RequestEvent.CLEAR, Actor.referrer(referrerId), REASON_CAPACITY_REACHED);
        offer.setStatus(ReferrerOffer.Status.CLEARED);
        return new ClearResult(offerId, n);
    }

    /** Offer/opportunity deleted: close every pre-referral request on the offer (points are not given back). */
    @Transactional
    public int closeForDeletedOffer(ReferrerOffer offer, Actor actor, String reasonCode) {
        return closeAll(offer, RequestStatus.PRE_REFERRAL, RequestEvent.DELETE_OPPORTUNITY, actor, reasonCode);
    }

    private int closeAll(ReferrerOffer offer, Set<RequestStatus> statuses, RequestEvent event, Actor actor, String reason) {
        List<ReferralRequest> list = requests.findByOfferIdAndStatusIn(offer.getId(), statuses);
        for (ReferralRequest r : list) {
            if (r.getStatus() == RequestStatus.ACCEPTED) offer.setAcceptedCount(Math.max(0, offer.getAcceptedCount() - 1));
            apply(r, event, actor, reason, null);
        }
        return list.size();
    }

    /** Called by the expiry job, one request per transaction. */
    @Transactional
    public void expire(Long requestId) {
        ReferralRequest r = requests.findForUpdate(requestId).orElse(null);
        if (r == null || !RequestStatus.PRE_REFERRAL.contains(r.getStatus())
                || r.getExpiresAt() == null || r.getExpiresAt().isAfter(Instant.now(clock))) {
            return; // changed since it was selected
        }
        if (r.getStatus() == RequestStatus.ACCEPTED) {
            ReferrerOffer offer = offers.findForUpdate(r.getOfferId()).orElseThrow();
            offer.setAcceptedCount(Math.max(0, offer.getAcceptedCount() - 1));
            offer.syncCapacityStatus();
        }
        apply(r, RequestEvent.EXPIRE, Actor.SYSTEM, REASON_NO_RESPONSE, null);
    }

    // ------------------------------------------------------------------ core

    /** The single place where a request changes status. */
    void apply(ReferralRequest r, RequestEvent event, Actor actor, String reasonCode, String reasonText) {
        apply(r, event, actor, reasonCode, reasonText, true);
    }

    /** @param notify false: the other side isn't alerted (the job seeker's "I was rejected" goes to nobody) */
    void apply(ReferralRequest r, RequestEvent event, Actor actor, String reasonCode, String reasonText, boolean notify) {
        RequestStatus from = r.getStatus();
        RequestStatus to = RequestStateMachine.next(from, event, actor.type());
        Instant now = Instant.now(clock);
        r.setStatus(to);
        r.setExpiresAt(deadlineFor(to, now));
        r.setUpdatedAt(now);
        // referred: "Any news from the company?" every week; any other step: no question
        r.setStatusCheckNextAt(to == RequestStatus.REFERRED
                ? now.plus(Duration.ofDays(settings.getInt(SettingKey.STATUS_CHECK_EVERY_DAYS))) : null);
        r.setStatusCheckAskedAt(null);
        r.setStatusCheckReminded(false);

        recordHistory(r, from, to, actor, reasonCode, reasonText);
        if (notify) notifyParties(r, from, to, actor, reasonCode);
    }

    private Instant deadlineFor(RequestStatus status, Instant now) {
        return switch (status) {
            case REQUESTED, UNDER_REVIEW -> now.plus(Duration.ofHours(settings.getInt(SettingKey.REQUEST_RESPONSE_HOURS)));
            case ACCEPTED -> now.plus(Duration.ofDays(settings.getInt(SettingKey.ACCEPTED_TIMEOUT_DAYS)));
            case REFERRED -> now.plus(Duration.ofDays(settings.getInt(SettingKey.REFERRED_TIMEOUT_DAYS)));
            default -> null;
        };
    }

    private void recordHistory(ReferralRequest r, RequestStatus from, RequestStatus to, Actor actor,
                               String reasonCode, String reasonText) {
        RequestStatusHistory h = new RequestStatusHistory();
        h.setRequestId(r.getId());
        h.setFromStatus(from);
        h.setToStatus(to);
        h.setActorId(actor.userId());
        h.setActorType(actor.type());
        h.setReasonCode(reasonCode);
        h.setReasonText(reasonText);
        h.setCreatedAt(Instant.now(clock));
        history.save(h);
    }

    /** Every status change notifies the other party; system/admin changes notify both. */
    private void notifyParties(ReferralRequest r, RequestStatus from, RequestStatus to, Actor actor, String reasonCode) {
        Map<String, Object> payload = new HashMap<>();
        payload.put("requestId", r.getId());
        payload.put("from", from.name());
        payload.put("to", to.name());
        if (reasonCode != null) payload.put("reason", reasonCode);
        payload.put("link", "/requests/" + r.getId());
        if (actor.type() != ActorType.CANDIDATE) notifications.notify(r.getCandidateId(), NotificationType.REQUEST_STATUS_CHANGED, payload);
        if (actor.type() != ActorType.REFERRER) notifications.notify(r.getReferrerId(), NotificationType.REQUEST_STATUS_CHANGED, payload);
    }

    /**
     * The interview is confirmed: the consultation fee is due, or, for a free referral (price 0), there is nothing to
     * pay, no proof and no commission, so the request is completed at once.
     */
    private void interviewConfirmed(ReferralRequest r) {
        if (isFree(r)) {
            apply(r, RequestEvent.COMPLETE, Actor.SYSTEM, "FREE_REFERRAL", null);
            return;
        }
        events.publishEvent(new PaymentDueEvent(r.getId()));
    }

    /**
     * Normally the job seeker can write only after the referrer's first message. Once an interview is confirmed they can
     * write anyway, to ask the referrer how to prepare.
     */
    private void openChatForPrep(ReferralRequest r) {
        if (r.getChatStartedAt() == null) r.setChatStartedAt(Instant.now(clock));
    }

    public static boolean isFree(ReferralRequest r) {
        return r.getPrice() == null || r.getPrice().signum() == 0;
    }

    // ------------------------------------------------------------------ payments / disputes / admin (phases 6-7)

    /** Payment confirmed (by the referrer in Direct mode, by an admin in Via-platform mode): PAID then COMPLETED. */
    @Transactional
    public ReferralRequest completePayment(Long requestId, Actor actor) {
        ReferralRequest r = lockOwned(requestId, actor);
        if (r.getInterviewClaimedAt() != null) {
            throw ApiException.conflict("INTERVIEW_NOT_CONFIRMED", "The interview is still waiting for the candidate's confirmation");
        }
        apply(r, RequestEvent.CONFIRM_PAYMENT, actor, null, null);
        apply(r, RequestEvent.COMPLETE, Actor.SYSTEM, null, null);
        return r;
    }

    /** The job seeker says the interview the referrer reported didn't happen: the request is flagged for an admin. */
    @Transactional
    public ReferralRequest disputeInterview(Long candidateId, Long requestId) {
        ReferralRequest r = lockOwned(requestId, Actor.candidate(candidateId));
        if (r.getStatus() != RequestStatus.INTERVIEW_SCHEDULED || r.getInterviewClaimedAt() == null) {
            throw ApiException.conflict("NOTHING_TO_DISPUTE", "There is no interview claim waiting for your answer");
        }
        r.setInterviewClaimedAt(null);
        r.setDisputed(true);
        recordHistory(r, r.getStatus(), r.getStatus(), Actor.candidate(candidateId), "INTERVIEW_DISPUTED", null);
        return r;
    }

    /** Admin decides a disputed interview did happen: payment becomes due. */
    @Transactional
    public ReferralRequest adminConfirmInterview(Long adminId, Long requestId) {
        ReferralRequest r = lockOwned(requestId, Actor.admin(adminId));
        if (r.getStatus() != RequestStatus.INTERVIEW_SCHEDULED) throw ApiException.conflict("INVALID_TRANSITION", "No interview to confirm");
        r.setInterviewClaimedAt(null);
        recordHistory(r, r.getStatus(), r.getStatus(), Actor.admin(adminId), "INTERVIEW_CONFIRMED_BY_ADMIN", null);
        interviewConfirmed(r);
        return r;
    }

    /**
     * Admin closes a referred / interview request with nothing to pay. A referred one ends as "not selected"; an
     * interview can't (the job seeker pays once there is one), so a disputed claim that turned out false is cancelled.
     */
    @Transactional
    public ReferralRequest adminCloseWithoutPayment(Long adminId, Long requestId, String reason) {
        ReferralRequest r = lockOwned(requestId, Actor.admin(adminId));
        r.setInterviewClaimedAt(null);
        RequestEvent event = r.getStatus() == RequestStatus.INTERVIEW_SCHEDULED ? RequestEvent.CANCEL : RequestEvent.MARK_NOT_SELECTED;
        apply(r, event, Actor.admin(adminId), "CLOSED_BY_ADMIN", reason);
        return r;
    }

    /**
     * An admin blocked someone over a report on this request: it ends. The job seeker blocked → done (Completed) on
     * the referrer's side; the referrer blocked → Cancelled for the job seeker. Nothing happens to an ended request.
     */
    @Transactional
    public ReferralRequest adminCloseAfterReport(Long adminId, Long requestId, boolean jobSeekerBlocked, String note) {
        ReferralRequest r = lockOwned(requestId, Actor.admin(adminId));
        if (r.getStatus().isTerminal()) return r;
        r.setInterviewClaimedAt(null);
        if (jobSeekerBlocked) {
            apply(r, RequestEvent.CLOSE_AFTER_REPORT, Actor.admin(adminId), "CLOSED_AFTER_REPORT", note);
        } else {
            if (r.getStatus() == RequestStatus.ACCEPTED) {
                ReferrerOffer offer = offers.findForUpdate(r.getOfferId()).orElseThrow();
                offer.setAcceptedCount(Math.max(0, offer.getAcceptedCount() - 1));
                offer.syncCapacityStatus();
            }
            apply(r, RequestEvent.CANCEL, Actor.admin(adminId), "CLOSED_AFTER_REPORT", note);
        }
        return r;
    }

    @Transactional
    public void setDisputed(Long requestId, boolean disputed) {
        requests.findForUpdate(requestId).orElseThrow(() -> ApiException.notFound("Request")).setDisputed(disputed);
    }

    /** Candidate blocked: their pre-referral requests are cancelled (no refund), freeing referrer capacity. */
    @Transactional
    public int cancelForBlockedCandidate(Long candidateId, Long adminId) {
        return cancelOpenForCandidate(candidateId, Actor.admin(adminId), "USER_BLOCKED");
    }

    /** Candidate deleted their account: the same as blocked, done by the system. */
    @Transactional
    public int cancelForDeletedCandidate(Long candidateId) {
        return cancelOpenForCandidate(candidateId, Actor.SYSTEM, "ACCOUNT_DELETED");
    }

    private int cancelOpenForCandidate(Long candidateId, Actor actor, String reason) {
        List<ReferralRequest> list = requests.findByCandidateIdAndStatusIn(candidateId, RequestStatus.PRE_REFERRAL);
        for (ReferralRequest r : list) {
            if (r.getStatus() == RequestStatus.ACCEPTED) {
                ReferrerOffer offer = offers.findForUpdate(r.getOfferId()).orElseThrow();
                offer.setAcceptedCount(Math.max(0, offer.getAcceptedCount() - 1));
                offer.syncCapacityStatus();
            }
            apply(r, RequestEvent.CANCEL, actor, reason, null);
        }
        return list.size();
    }

    private ReferralRequest lockOwned(Long requestId, Actor actor) {
        ReferralRequest r = requests.findForUpdate(requestId).orElseThrow(() -> ApiException.notFound("Request"));
        boolean owns = switch (actor.type()) {
            case CANDIDATE -> r.getCandidateId().equals(actor.userId());
            case REFERRER -> r.getReferrerId().equals(actor.userId());
            case ADMIN, SYSTEM -> true;
        };
        // 404, not 403: don't reveal that the request exists.
        if (!owns) throw new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND", "Request not found");
        return r;
    }

    // ------------------------------------------------------------------ reads

    public ReferralRequest getVisible(Long requestId, Actor actor) {
        ReferralRequest r = requests.findById(requestId).orElseThrow(() -> ApiException.notFound("Request"));
        boolean visible = switch (actor.type()) {
            case CANDIDATE -> r.getCandidateId().equals(actor.userId());
            case REFERRER -> r.getReferrerId().equals(actor.userId());
            case ADMIN, SYSTEM -> true;
        };
        if (!visible) throw ApiException.notFound("Request");
        return r;
    }

    public List<HistoryEntry> history(Long requestId, Actor actor) {
        getVisible(requestId, actor);
        return history.findByRequestIdOrderByCreatedAtAscIdAsc(requestId).stream()
                .map(h -> new HistoryEntry(h.getFromStatus(), h.getToStatus(), h.getActorType(),
                        h.getReasonCode(), h.getReasonText(), h.getCreatedAt()))
                .toList();
    }
}
