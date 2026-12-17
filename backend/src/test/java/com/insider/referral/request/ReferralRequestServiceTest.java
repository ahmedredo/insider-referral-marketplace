package com.insider.referral.request;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.file.FileService;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.opportunity.Opportunity;
import com.insider.referral.opportunity.OpportunityRepository;
import com.insider.referral.opportunity.ReferrerOffer;
import com.insider.referral.opportunity.ReferrerOfferRepository;
import com.insider.referral.profile.CandidateProfile;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.profile.Guards;
import com.insider.referral.profile.ReferrerProfile;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.request.RequestDtos.CreateRequest;
import com.insider.referral.request.RequestDtos.RejectRequest;
import com.insider.referral.settings.SettingRepository;
import com.insider.referral.settings.SettingsService;
import com.insider.referral.user.Role;
import com.insider.referral.user.User;

/** Business rules of spec 5 + 6 around the state machine. */
class ReferralRequestServiceTest {
    static final long CANDIDATE = 1L, REFERRER = 2L, OTHER_REFERRER = 3L, OFFER = 10L, OTHER_OFFER = 11L, OPP = 20L, CV = 99L;
    static final Instant NOW = Instant.parse("2026-11-29T10:00:00Z");

    ReferralRequestRepository requests = mock(ReferralRequestRepository.class);
    RequestStatusHistoryRepository history = mock(RequestStatusHistoryRepository.class);
    ReferrerOfferRepository offers = mock(ReferrerOfferRepository.class);
    OpportunityRepository opportunities = mock(OpportunityRepository.class);
    CandidateProfileRepository candidates = mock(CandidateProfileRepository.class);
    ReferrerProfileRepository referrers = mock(ReferrerProfileRepository.class);
    PointsService points = mock(PointsService.class);
    FileService files = mock(FileService.class);
    NotificationService notifications = mock(NotificationService.class);
    SettingRepository settingRepo = mock(SettingRepository.class);
    SettingsService settings = new SettingsService(settingRepo);
    Guards guards = mock(Guards.class);
    Clock clock = Clock.fixed(NOW, ZoneOffset.UTC);
    ProofService proofService = mock(ProofService.class);
    ReferralRequestService.CommissionGate commissionGate = mock(ReferralRequestService.CommissionGate.class);
    org.springframework.context.ApplicationEventPublisher events = mock(org.springframework.context.ApplicationEventPublisher.class);
    com.insider.referral.profile.CandidateCvRepository cvs = mock(com.insider.referral.profile.CandidateCvRepository.class);

    ReferralRequestService service;
    ReferrerOffer offer;
    ReferrerProfile referrerProfile;
    List<ReferralRequest> previous = new ArrayList<>();

    @BeforeEach
    void setUp() {
        service = new ReferralRequestService(requests, history, offers, opportunities, candidates, referrers, points,
                files, notifications, settings, guards, new RateLimiter.InMemory(clock), clock, proofService, commissionGate, events, cvs);

        User candidate = new User();
        candidate.setId(CANDIDATE);
        candidate.setRole(Role.CANDIDATE);
        candidate.setLinkedinUrl("linkedin.com/in/candidate");
        when(guards.requireCandidate(CANDIDATE)).thenReturn(candidate);

        referrerProfile = new ReferrerProfile();
        referrerProfile.setUserId(REFERRER);
        referrerProfile.setVerificationStatus(ReferrerProfile.VerificationStatus.VERIFIED);
        referrerProfile.setPayoutMode(ReferrerProfile.PayoutMode.PLATFORM);
        when(referrers.findById(REFERRER)).thenReturn(Optional.of(referrerProfile));
        when(guards.requireVerifiedReferrer(REFERRER)).thenReturn(referrerProfile);
        when(guards.requireVerifiedReferrer(OTHER_REFERRER)).thenReturn(new ReferrerProfile());

        offer = new ReferrerOffer();
        offer.setId(OFFER);
        offer.setOpportunityId(OPP);
        offer.setReferrerId(REFERRER);
        offer.setPrice(new BigDecimal("200"));
        offer.setCapacity(2);
        when(offers.findById(OFFER)).thenReturn(Optional.of(offer));
        when(offers.findForUpdate(OFFER)).thenReturn(Optional.of(offer));

        Opportunity opp = new Opportunity();
        opp.setId(OPP);
        opp.setTitle("Backend Engineer");
        when(opportunities.findById(OPP)).thenReturn(Optional.of(opp));

        CandidateProfile cp = new CandidateProfile();
        cp.setUserId(CANDIDATE);
        when(candidates.findById(CANDIDATE)).thenReturn(Optional.of(cp));
        com.insider.referral.profile.CandidateCv cv = new com.insider.referral.profile.CandidateCv();
        cv.setId(CV);
        cv.setUserId(CANDIDATE);
        cv.setLabel("Backend");
        cv.setUrl("https://drive.google.com/file/d/abc/view");
        when(cvs.findByUserIdOrderByIdAsc(CANDIDATE)).thenReturn(List.of(cv));

        when(requests.findByCandidateIdAndOpportunityId(CANDIDATE, OPP)).thenReturn(previous);
        when(requests.saveAndFlush(any())).thenAnswer(inv -> {
            ReferralRequest r = inv.getArgument(0);
            r.setId(500L);
            return r;
        });
        when(points.charge(CANDIDATE)).thenReturn(1);
    }

    private ReferralRequest existing(long id, RequestStatus status) {
        ReferralRequest r = new ReferralRequest();
        r.setId(id);
        r.setOfferId(OFFER);
        r.setOpportunityId(OPP);
        r.setCandidateId(CANDIDATE);
        r.setReferrerId(REFERRER);
        r.setStatus(status);
        r.setPrice(new BigDecimal("200"));
        r.setPointsCharged(1);
        r.setExpiresAt(NOW.minusSeconds(1));
        when(requests.findForUpdate(id)).thenReturn(Optional.of(r));
        return r;
    }

    private ReferralRequest previousRequest(long offerId, RequestStatus status) {
        ReferralRequest r = new ReferralRequest();
        r.setOfferId(offerId);
        r.setStatus(status);
        previous.add(r);
        return r;
    }

    private static CreateRequest createBody() { return new CreateRequest(OFFER, null, null, "hi"); }

    // ---------------------------------------------------------------- create

    @Test
    void createChargesPointUsesFirstCvLinkAndSets72hExpiry() {
        ReferralRequest r = service.create(CANDIDATE, createBody());

        assertThat(r.getStatus()).isEqualTo(RequestStatus.REQUESTED);
        assertThat(r.getCvUrl()).isEqualTo("https://drive.google.com/file/d/abc/view");
        assertThat(r.getCvLabel()).isEqualTo("Backend");
        assertThat(r.getLinkedinUrl()).isEqualTo("linkedin.com/in/candidate");
        assertThat(r.getPrice()).isEqualByComparingTo("200");
        assertThat(r.getPointsCharged()).isEqualTo(1);
        assertThat(r.getExpiresAt()).isEqualTo(NOW.plus(Duration.ofHours(72)));
        verify(points).charge(CANDIDATE);
        verify(notifications).notify(eq(REFERRER), eq(NotificationType.NEW_REQUEST), anyMap());
        verify(history).save(argThat(h -> h.getFromStatus() == null && h.getToStatus() == RequestStatus.REQUESTED));
    }

    @Test
    void onlyOneActiveRequestPerOpportunity() {
        previousRequest(OTHER_OFFER, RequestStatus.UNDER_REVIEW);
        assertCode(() -> service.create(CANDIDATE, createBody()), "ACTIVE_REQUEST_EXISTS");
        verify(points, never()).charge(anyLong());
    }

    @Test
    void reRequestAfterNotCandidatesFaultGoesToAnotherReferrer() {
        previousRequest(OTHER_OFFER, RequestStatus.EXPIRED);
        previousRequest(12L, RequestStatus.CLOSED_BY_REFERRER);
        previousRequest(13L, RequestStatus.OPPORTUNITY_DELETED);
        assertThat(service.create(CANDIDATE, createBody()).getStatus()).isEqualTo(RequestStatus.REQUESTED);
    }

    @Test
    void reRequestToTheSameReferrerIsRefused() {
        previousRequest(OFFER, RequestStatus.EXPIRED);
        assertCode(() -> service.create(CANDIDATE, createBody()), "PICK_ANOTHER_REFERRER");
    }

    @Test
    void rejectionBlocksReRequestByDefault() {
        previousRequest(OTHER_OFFER, RequestStatus.REJECTED);
        assertCode(() -> service.create(CANDIDATE, createBody()), "REREQUEST_NOT_ALLOWED");
    }

    @Test
    void rejectionAllowsReRequestWhenConfigured() {
        settings.update(Map.of("request.allowReRequestAfterRejection", "true"));
        previousRequest(OTHER_OFFER, RequestStatus.REJECTED);
        assertThat(service.create(CANDIDATE, createBody()).getStatus()).isEqualTo(RequestStatus.REQUESTED);
    }

    @Test
    void cannotRequestAgainAfterBeingReferred() {
        previousRequest(OTHER_OFFER, RequestStatus.NOT_SELECTED);
        assertCode(() -> service.create(CANDIDATE, createBody()), "ALREADY_PROCESSED");
    }

    @Test
    void fullOrClearedOfferTakesNoNewRequests() {
        offer.setStatus(ReferrerOffer.Status.FULL);
        assertCode(() -> service.create(CANDIDATE, createBody()), "OFFER_CLOSED");
        offer.setStatus(ReferrerOffer.Status.CLEARED);
        assertCode(() -> service.create(CANDIDATE, createBody()), "OFFER_CLOSED");
    }

    @Test
    void noPointsNoRequest() {
        when(points.charge(CANDIDATE)).thenThrow(ApiException.conflict("NOT_ENOUGH_POINTS", "none"));
        assertCode(() -> service.create(CANDIDATE, createBody()), "NOT_ENOUGH_POINTS");
        verify(requests, never()).saveAndFlush(any());
    }

    // ---------------------------------------------------------------- referrer actions

    @Test
    void acceptAutoOpensLocksPayoutModeAndFillsCapacity() {
        offer.setAcceptedCount(1);
        ReferralRequest r = existing(1, RequestStatus.REQUESTED);

        service.accept(REFERRER, 1L);

        assertThat(r.getStatus()).isEqualTo(RequestStatus.ACCEPTED);
        assertThat(r.getPayoutMode()).isEqualTo(ReferrerProfile.PayoutMode.PLATFORM);
        assertThat(r.getExpiresAt()).isEqualTo(NOW.plus(Duration.ofDays(21)));
        assertThat(offer.getAcceptedCount()).isEqualTo(2);
        assertThat(offer.getStatus()).isEqualTo(ReferrerOffer.Status.FULL);
        ArgumentCaptor<RequestStatusHistory> h = ArgumentCaptor.forClass(RequestStatusHistory.class);
        verify(history, times(2)).save(h.capture());
        assertThat(h.getAllValues()).extracting(RequestStatusHistory::getToStatus)
                .containsExactly(RequestStatus.UNDER_REVIEW, RequestStatus.ACCEPTED);
    }

    @Test
    void acceptBeyondCapacityFails() {
        offer.setAcceptedCount(2);
        existing(1, RequestStatus.UNDER_REVIEW);
        assertCode(() -> service.accept(REFERRER, 1L), "OFFER_FULL");
    }

    @Test
    void anotherReferrerCannotTouchTheRequest() {
        existing(1, RequestStatus.UNDER_REVIEW);
        assertCode(() -> service.accept(OTHER_REFERRER, 1L), "NOT_FOUND");
    }

    @Test
    void rejectionWithOtherOrNeedsImprovementRequiresFeedback() {
        existing(1, RequestStatus.UNDER_REVIEW);
        assertCode(() -> service.reject(REFERRER, 1L, new RejectRequest(RejectionReason.OTHER, " ")), "FEEDBACK_REQUIRED");
        assertCode(() -> service.reject(REFERRER, 1L, new RejectRequest(RejectionReason.CV_NEEDS_IMPROVEMENT, null)), "FEEDBACK_REQUIRED");
    }

    @Test
    void rejectionNoteReachesTheCandidateWithContactDetailsHidden() {
        ReferralRequest r = existing(1, RequestStatus.UNDER_REVIEW);
        service.reject(REFERRER, 1L, new RejectRequest(RejectionReason.CV_NEEDS_IMPROVEMENT,
                "  Strengthen the system design section. Ping me at ref@corp.com  "));
        assertThat(r.getStatus()).isEqualTo(RequestStatus.REJECTED);
        assertThat(r.getRejectionReason()).isEqualTo(RejectionReason.CV_NEEDS_IMPROVEMENT);
        verify(history).save(argThat(h -> h.getToStatus() == RequestStatus.REJECTED
                && "Strengthen the system design section. Ping me at [hidden]".equals(h.getReasonText())));
    }

    @Test
    void rejectionIsNotRefunded() {
        ReferralRequest r = existing(1, RequestStatus.UNDER_REVIEW);
        service.reject(REFERRER, 1L, new RejectRequest(RejectionReason.CV_NOT_MATCH, null));
        assertThat(r.getStatus()).isEqualTo(RequestStatus.REJECTED);
        assertThat(r.getRejectionReason()).isEqualTo(RejectionReason.CV_NOT_MATCH);
        assertThat(r.getExpiresAt()).isNull();
        verify(points, never()).refund(anyLong(), anyInt());
        verify(notifications).notify(eq(CANDIDATE), eq(NotificationType.REQUEST_STATUS_CHANGED), anyMap());
    }

    // ---------------------------------------------------------------- clear / expiry / refunds

    @Test
    void clearClosesPreReferralRequestsAndClosesOfferWithoutRefunds() {
        offer.setAcceptedCount(1);
        ReferralRequest a = existing(1, RequestStatus.REQUESTED);
        ReferralRequest b = existing(2, RequestStatus.UNDER_REVIEW);
        ReferralRequest c = existing(3, RequestStatus.ACCEPTED);
        when(requests.findByOfferIdAndStatusIn(eq(OFFER), anySet())).thenReturn(List.of(a, b, c));

        var result = service.clearOffer(REFERRER, OFFER);

        assertThat(result.closedRequests()).isEqualTo(3);
        assertThat(List.of(a, b, c)).allSatisfy(r -> {
            assertThat(r.getStatus()).isEqualTo(RequestStatus.CLOSED_BY_REFERRER);
            assertThat(r.isPointsRefunded()).isFalse();
        });
        verify(points, never()).refund(anyLong(), anyInt()); // the job seeker never gets points back
        verify(history, times(3)).save(argThat(h -> "CAPACITY_REACHED".equals(h.getReasonCode())));
        assertThat(offer.getStatus()).isEqualTo(ReferrerOffer.Status.CLEARED);
    }

    @Test
    void clearOnlyTargetsPreReferralStatuses() {
        when(requests.findByOfferIdAndStatusIn(eq(OFFER), anySet())).thenReturn(List.of());
        service.clearOffer(REFERRER, OFFER);
        verify(requests).findByOfferIdAndStatusIn(eq(OFFER), argThat(s ->
                s.equals(java.util.EnumSet.of(RequestStatus.REQUESTED, RequestStatus.UNDER_REVIEW, RequestStatus.ACCEPTED))));
    }

    @Test
    void clearExcludesAcceptedWhenConfigured() {
        settings.update(Map.of("request.clearIncludesAccepted", "false"));
        when(requests.findByOfferIdAndStatusIn(eq(OFFER), anySet())).thenReturn(List.of());
        service.clearOffer(REFERRER, OFFER);
        verify(requests).findByOfferIdAndStatusIn(eq(OFFER), argThat(s -> !s.contains(RequestStatus.ACCEPTED)));
    }

    @Test
    void clearingSomeoneElsesOfferIsForbidden() {
        assertCode(() -> service.clearOffer(OTHER_REFERRER, OFFER), "FORBIDDEN");
    }

    @Test
    void expiryKeepsThePointAndFreesCapacity() {
        offer.setAcceptedCount(2);
        offer.setStatus(ReferrerOffer.Status.FULL);
        ReferralRequest r = existing(1, RequestStatus.ACCEPTED);

        service.expire(1L);
        service.expire(1L); // second run is a no-op

        assertThat(r.getStatus()).isEqualTo(RequestStatus.EXPIRED);
        verify(points, never()).refund(anyLong(), anyInt()); // no reply in time: the point is not given back
        assertThat(offer.getAcceptedCount()).isEqualTo(1);
        assertThat(offer.getStatus()).isEqualTo(ReferrerOffer.Status.OPEN);
        // system change -> both parties hear about it
        verify(notifications).notify(eq(CANDIDATE), eq(NotificationType.REQUEST_STATUS_CHANGED), anyMap());
        verify(notifications).notify(eq(REFERRER), eq(NotificationType.REQUEST_STATUS_CHANGED), anyMap());
    }

    @Test
    void expiryIgnoresRequestsNotYetDue() {
        ReferralRequest r = existing(1, RequestStatus.REQUESTED);
        r.setExpiresAt(NOW.plusSeconds(60));
        service.expire(1L);
        assertThat(r.getStatus()).isEqualTo(RequestStatus.REQUESTED);
    }

    @Test
    void deletingTheOfferClosesPreReferralRequestsWithoutRefund() {
        ReferralRequest a = existing(1, RequestStatus.UNDER_REVIEW);
        when(requests.findByOfferIdAndStatusIn(OFFER, RequestStatus.PRE_REFERRAL)).thenReturn(List.of(a));
        service.closeForDeletedOffer(offer, Actor.referrer(REFERRER), ReferralRequestService.REASON_OFFER_DELETED);
        assertThat(a.getStatus()).isEqualTo(RequestStatus.OPPORTUNITY_DELETED);
        verify(points, never()).refund(anyLong(), anyInt());
    }

    // ---------------------------------------------------------------- interview / not selected

    @Test
    void referrerInterviewClaimNeedsCandidateConfirmation() {
        ReferralRequest r = existing(1, RequestStatus.REFERRED);
        service.markInterview(Actor.referrer(REFERRER), 1L);
        assertThat(r.getStatus()).isEqualTo(RequestStatus.INTERVIEW_SCHEDULED);
        assertThat(r.getInterviewClaimedAt()).isEqualTo(NOW);
        verify(events, never()).publishEvent(any(ReferralRequestService.PaymentDueEvent.class));
        // the job seeker is asked to answer (no date: nothing happens on its own)
        verify(notifications).notify(eq(CANDIDATE), eq(NotificationType.INTERVIEW_CONFIRM_NEEDED), any());

        service.confirmInterview(CANDIDATE, 1L);
        assertThat(r.getInterviewClaimedAt()).isNull();
        verify(events).publishEvent(new ReferralRequestService.PaymentDueEvent(1L));
    }

    @Test
    void candidateInterviewClaimMakesPaymentDueImmediately() {
        ReferralRequest r = existing(1, RequestStatus.REFERRED);
        service.markInterview(Actor.candidate(CANDIDATE), 1L);
        assertThat(r.getInterviewClaimedAt()).isNull();
        verify(events).publishEvent(new ReferralRequestService.PaymentDueEvent(1L));
    }

    @Test
    void referredWithoutInterviewFor2MonthsClosesAsNotSelectedWithoutRefund() {
        ReferralRequest r = existing(1, RequestStatus.ACCEPTED);
        r.setExpiresAt(null);
        service.markReferred(REFERRER, 1L);
        assertThat(r.getStatus()).isEqualTo(RequestStatus.REFERRED);
        assertThat(r.getExpiresAt()).isEqualTo(NOW.plus(Duration.ofDays(60)));

        service.closeReferredWithoutInterview(1L);           // not due yet
        assertThat(r.getStatus()).isEqualTo(RequestStatus.REFERRED);

        r.setExpiresAt(NOW.minusSeconds(1));
        r.setDisputed(true);
        service.closeReferredWithoutInterview(1L);           // an open report: the admin decides
        assertThat(r.getStatus()).isEqualTo(RequestStatus.REFERRED);

        r.setDisputed(false);
        service.closeReferredWithoutInterview(1L);
        assertThat(r.getStatus()).isEqualTo(RequestStatus.NOT_SELECTED);
        assertThat(r.getStatus().isTerminal()).isTrue();
        verify(points, never()).refund(anyLong(), anyInt());
    }

    @Test
    void theJobSeekerSayingTheyWereRejectedClosesItWithoutTellingTheReferrer() {
        ReferralRequest r = existing(1, RequestStatus.REFERRED);
        clearInvocations(notifications);
        service.seekerWasRejected(CANDIDATE, 1L);
        assertThat(r.getStatus()).isEqualTo(RequestStatus.NOT_SELECTED);
        verifyNoInteractions(notifications);
        verify(points, never()).refund(anyLong(), anyInt());
        // only from "referred": once there's an interview the fee is due
        existing(2, RequestStatus.INTERVIEW_SCHEDULED);
        assertThatThrownBy(() -> service.seekerWasRejected(CANDIDATE, 2L)).isInstanceOf(ApiException.class);
    }

    @Test
    void blockingTheJobSeekerOverAReportEndsTheRequestAsDone() {
        ReferralRequest r = existing(1, RequestStatus.INTERVIEW_SCHEDULED);
        r.setInterviewClaimedAt(NOW.plusSeconds(60));
        service.adminCloseAfterReport(50L, 1L, true, null);
        assertThat(r.getStatus()).isEqualTo(RequestStatus.COMPLETED);
        assertThat(r.getInterviewClaimedAt()).isNull();
    }

    @Test
    void blockingTheReferrerOverAReportCancelsTheRequestAndFreesCapacity() {
        offer.setAcceptedCount(2);
        ReferralRequest r = existing(1, RequestStatus.ACCEPTED);
        service.adminCloseAfterReport(50L, 1L, false, null);
        assertThat(r.getStatus()).isEqualTo(RequestStatus.CANCELLED);
        assertThat(offer.getAcceptedCount()).isEqualTo(1);

        ReferralRequest referred = existing(2, RequestStatus.REFERRED);
        service.adminCloseAfterReport(50L, 2L, false, null);
        assertThat(referred.getStatus()).isEqualTo(RequestStatus.CANCELLED);

        ReferralRequest ended = existing(3, RequestStatus.NOT_SELECTED);
        service.adminCloseAfterReport(50L, 3L, false, null);   // already ended: left alone
        assertThat(ended.getStatus()).isEqualTo(RequestStatus.NOT_SELECTED);
    }

    @Test
    void historyNeverLeaksActorIdsToTheDto() {
        ReferralRequest r = existing(1, RequestStatus.REQUESTED);
        when(requests.findById(1L)).thenReturn(Optional.of(r));
        RequestStatusHistory h = new RequestStatusHistory();
        h.setActorId(REFERRER);
        h.setActorType(ActorType.REFERRER);
        h.setToStatus(RequestStatus.UNDER_REVIEW);
        when(history.findByRequestIdOrderByCreatedAtAscIdAsc(1L)).thenReturn(List.of(h));
        assertThat(RequestDtos.HistoryEntry.class.getRecordComponents()).extracting("name").doesNotContain("actorId");
        assertThat(service.history(1L, Actor.candidate(CANDIDATE))).hasSize(1);
        assertCode(() -> service.history(1L, Actor.candidate(777L)), "NOT_FOUND");
    }


    // ---------------------------------------------------------------- phases 6-7

    @Test
    void overdueCommissionBlocksAccepting() {
        existing(1, RequestStatus.UNDER_REVIEW);
        when(commissionGate.hasOverdueCommission(REFERRER)).thenReturn(true);
        assertCode(() -> service.accept(REFERRER, 1L), "COMMISSION_OVERDUE");
    }

    @Test
    void paymentCompletesTheRequestInTwoRecordedSteps() {
        ReferralRequest r = existing(1, RequestStatus.INTERVIEW_SCHEDULED);
        service.completePayment(1L, Actor.referrer(REFERRER));
        assertThat(r.getStatus()).isEqualTo(RequestStatus.COMPLETED);
        verify(history).save(argThat(h -> h.getToStatus() == RequestStatus.PAID && h.getActorType() == ActorType.REFERRER));
        verify(history).save(argThat(h -> h.getToStatus() == RequestStatus.COMPLETED && h.getActorType() == ActorType.SYSTEM));
    }

    @Test
    void paymentCannotCompleteWhileInterviewUnconfirmed() {
        ReferralRequest r = existing(1, RequestStatus.INTERVIEW_SCHEDULED);
        r.setInterviewClaimedAt(NOW.plusSeconds(60));
        assertCode(() -> service.completePayment(1L, Actor.referrer(REFERRER)), "INTERVIEW_NOT_CONFIRMED");
    }

    @Test
    void disputingTheInterviewStopsAutoConfirmAndFlagsTheRequest() {
        ReferralRequest r = existing(1, RequestStatus.INTERVIEW_SCHEDULED);
        r.setInterviewClaimedAt(NOW.plusSeconds(60));
        service.disputeInterview(CANDIDATE, 1L);
        assertThat(r.getInterviewClaimedAt()).isNull();
        assertThat(r.isDisputed()).isTrue();
        verify(events, never()).publishEvent(any(ReferralRequestService.PaymentDueEvent.class));
    }

    @Test
    void adminCanCancelAFalseInterviewClaimWithoutPayment() {
        ReferralRequest r = existing(1, RequestStatus.INTERVIEW_SCHEDULED);
        service.adminCloseWithoutPayment(99L, 1L, "No interview happened");
        assertThat(r.getStatus()).isEqualTo(RequestStatus.CANCELLED);
    }

    @Test
    void adminClosesAReferredRequestAsNotSelected() {
        ReferralRequest r = existing(1, RequestStatus.REFERRED);
        service.adminCloseWithoutPayment(99L, 1L, "HR never replied");
        assertThat(r.getStatus()).isEqualTo(RequestStatus.NOT_SELECTED);
    }

    @Test
    void blockingACandidateCancelsPreReferralRequestsWithoutRefund() {
        offer.setAcceptedCount(2);
        offer.setStatus(ReferrerOffer.Status.FULL);
        ReferralRequest a = existing(1, RequestStatus.REQUESTED);
        ReferralRequest b = existing(2, RequestStatus.ACCEPTED);
        when(requests.findByCandidateIdAndStatusIn(CANDIDATE, RequestStatus.PRE_REFERRAL)).thenReturn(List.of(a, b));
        assertThat(service.cancelForBlockedCandidate(CANDIDATE, 99L)).isEqualTo(2);
        assertThat(List.of(a, b)).allSatisfy(r -> assertThat(r.getStatus()).isEqualTo(RequestStatus.CANCELLED));
        verify(points, never()).refund(anyLong(), anyInt());
        assertThat(offer.getStatus()).isEqualTo(ReferrerOffer.Status.OPEN);
    }

    @Test
    void sentToHrCanCarryAProof() {
        ReferralRequest r = existing(1, RequestStatus.ACCEPTED);
        service.markReferred(REFERRER, 1L, 555L);
        verify(proofService).record(r, REFERRER, Proof.Type.REFERRAL, 555L);
    }

    private static void assertCode(Runnable call, String code) {
        assertThatThrownBy(call::run).isInstanceOf(ApiException.class).extracting("code").isEqualTo(code);
    }
}
