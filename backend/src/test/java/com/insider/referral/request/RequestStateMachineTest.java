package com.insider.referral.request;

import static com.insider.referral.request.ActorType.*;
import static com.insider.referral.request.RequestEvent.*;
import static com.insider.referral.request.RequestStatus.*;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.EnumSet;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.EnumSource;

import com.insider.referral.common.ApiException;

class RequestStateMachineTest {

    @ParameterizedTest(name = "{0} --{1}/{2}--> {3}")
    @CsvSource({
            "REQUESTED, OPEN, REFERRER, UNDER_REVIEW",
            "REQUESTED, EXPIRE, SYSTEM, EXPIRED",
            "REQUESTED, CLEAR, REFERRER, CLOSED_BY_REFERRER",
            "REQUESTED, DELETE_OPPORTUNITY, REFERRER, OPPORTUNITY_DELETED",
            "UNDER_REVIEW, ACCEPT, REFERRER, ACCEPTED",
            "UNDER_REVIEW, REJECT, REFERRER, REJECTED",
            "UNDER_REVIEW, EXPIRE, SYSTEM, EXPIRED",
            "UNDER_REVIEW, CLEAR, REFERRER, CLOSED_BY_REFERRER",
            "UNDER_REVIEW, DELETE_OPPORTUNITY, ADMIN, OPPORTUNITY_DELETED",
            "ACCEPTED, MARK_REFERRED, REFERRER, REFERRED",
            "ACCEPTED, EXPIRE, SYSTEM, EXPIRED",
            "ACCEPTED, CLEAR, REFERRER, CLOSED_BY_REFERRER",
            "ACCEPTED, DELETE_OPPORTUNITY, SYSTEM, OPPORTUNITY_DELETED",
            "REFERRED, MARK_INTERVIEW, CANDIDATE, INTERVIEW_SCHEDULED",
            "REFERRED, MARK_INTERVIEW, REFERRER, INTERVIEW_SCHEDULED",
            "REFERRED, MARK_NOT_SELECTED, SYSTEM, NOT_SELECTED",
            "REFERRED, MARK_NOT_SELECTED, ADMIN, NOT_SELECTED",
            "REFERRED, CLOSE_AFTER_REPORT, ADMIN, COMPLETED",
            "INTERVIEW_SCHEDULED, CLOSE_AFTER_REPORT, ADMIN, COMPLETED",
            "INTERVIEW_SCHEDULED, CONFIRM_PAYMENT, REFERRER, PAID",
            "INTERVIEW_SCHEDULED, CONFIRM_PAYMENT, ADMIN, PAID",
            "PAID, COMPLETE, SYSTEM, COMPLETED",
            "INTERVIEW_SCHEDULED, CANCEL, ADMIN, CANCELLED",
            "REQUESTED, CANCEL, ADMIN, CANCELLED",
            "ACCEPTED, CANCEL, SYSTEM, CANCELLED",
    })
    void allowedTransitions(RequestStatus from, RequestEvent event, ActorType actor, RequestStatus to) {
        assertThat(RequestStateMachine.next(from, event, actor)).isEqualTo(to);
    }

    @ParameterizedTest
    @EnumSource(value = RequestStatus.class, names = {"REJECTED", "EXPIRED", "CLOSED_BY_REFERRER", "OPPORTUNITY_DELETED", "NOT_SELECTED", "COMPLETED", "CANCELLED"})
    void terminalStatesAcceptNoEventFromAnyActor(RequestStatus terminal) {
        assertThat(terminal.isTerminal()).isTrue();
        for (RequestEvent e : RequestEvent.values()) {
            for (ActorType a : ActorType.values()) {
                assertThat(RequestStateMachine.canApply(terminal, e, a)).as("%s %s %s", terminal, e, a).isFalse();
            }
        }
    }

    @Test
    void referredAndLaterAreUntouchedByClearDeleteOrExpiry() {
        for (RequestStatus s : EnumSet.of(REFERRED, INTERVIEW_SCHEDULED, PAID)) {
            for (RequestEvent e : EnumSet.of(CLEAR, DELETE_OPPORTUNITY, EXPIRE, CANCEL)) {
                for (ActorType a : ActorType.values()) {
                    // the exceptions: an admin cancels a false interview claim, or a referral after blocking the referrer
                    if ((s == INTERVIEW_SCHEDULED || s == REFERRED) && e == CANCEL && a == ActorType.ADMIN) continue;
                    assertThat(RequestStateMachine.canApply(s, e, a)).as("%s %s %s", s, e, a).isFalse();
                }
            }
        }
    }

    @Test
    void candidateCannotDriveReferrerSteps() {
        assertForbidden(UNDER_REVIEW, ACCEPT, CANDIDATE);
        assertForbidden(UNDER_REVIEW, REJECT, CANDIDATE);
        assertForbidden(ACCEPTED, MARK_REFERRED, CANDIDATE);
        assertForbidden(REQUESTED, OPEN, CANDIDATE);
        assertForbidden(INTERVIEW_SCHEDULED, CONFIRM_PAYMENT, CANDIDATE);
    }

    @Test
    void onlySystemExpires() {
        assertForbidden(REQUESTED, EXPIRE, REFERRER);
        assertForbidden(REQUESTED, EXPIRE, CANDIDATE);
        assertForbidden(REQUESTED, EXPIRE, ADMIN);
    }

    @Test
    void referrerCannotDeclareNotSelected() {
        assertForbidden(REFERRED, MARK_NOT_SELECTED, REFERRER);
        // the job seeker can: "I was rejected" (answering "Any news?"); otherwise it closes by itself after 2 months
        assertThat(RequestStateMachine.next(REFERRED, MARK_NOT_SELECTED, CANDIDATE)).isEqualTo(NOT_SELECTED);
        assertThatThrownBy(() -> RequestStateMachine.next(INTERVIEW_SCHEDULED, MARK_NOT_SELECTED, CANDIDATE)).isInstanceOf(ApiException.class);
    }

    @Test
    void anInterviewIsNeverNotSelected_theJobSeekerPays() {
        assertInvalid(INTERVIEW_SCHEDULED, MARK_NOT_SELECTED);
        assertForbidden(INTERVIEW_SCHEDULED, CANCEL, CANDIDATE);
        assertForbidden(INTERVIEW_SCHEDULED, CANCEL, REFERRER);
        assertForbidden(REQUESTED, CANCEL, REFERRER);
    }

    @Test
    void cannotSkipSteps() {
        assertInvalid(REQUESTED, ACCEPT);          // must be opened first (service auto-opens)
        assertInvalid(REQUESTED, MARK_REFERRED);
        assertInvalid(UNDER_REVIEW, MARK_REFERRED);
        assertInvalid(ACCEPTED, MARK_INTERVIEW);
        assertInvalid(REFERRED, CONFIRM_PAYMENT);
        assertInvalid(REFERRED, COMPLETE);
    }

    @Test
    void aFreeReferralCompletesFromTheInterviewOnlyThroughTheSystem() {
        // the service does this only when the price is 0 (nothing to pay); people can't skip the payment themselves
        assertThat(RequestStateMachine.next(INTERVIEW_SCHEDULED, COMPLETE, SYSTEM)).isEqualTo(COMPLETED);
        assertForbidden(INTERVIEW_SCHEDULED, COMPLETE, REFERRER);
        assertForbidden(INTERVIEW_SCHEDULED, COMPLETE, CANDIDATE);
    }

    @Test
    void statusSetsAreConsistent() {
        assertThat(RequestStatus.ACTIVE).doesNotContainAnyElementsOf(RequestStatus.TERMINAL);
        assertThat(RequestStatus.ACTIVE).containsAll(RequestStatus.PRE_REFERRAL);
        assertThat(RequestStatus.ACTIVE.size() + RequestStatus.TERMINAL.size()).isEqualTo(RequestStatus.values().length);
    }

    private static void assertForbidden(RequestStatus from, RequestEvent e, ActorType a) {
        assertThatThrownBy(() -> RequestStateMachine.next(from, e, a))
                .isInstanceOf(ApiException.class)
                .extracting("code").isEqualTo("ACTOR_NOT_ALLOWED");
    }

    private static void assertInvalid(RequestStatus from, RequestEvent e) {
        for (ActorType a : ActorType.values()) {
            assertThatThrownBy(() -> RequestStateMachine.next(from, e, a))
                    .isInstanceOf(ApiException.class)
                    .extracting("code").isEqualTo("INVALID_TRANSITION");
        }
    }
}
