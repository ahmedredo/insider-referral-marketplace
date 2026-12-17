package com.insider.referral.request;

import static com.insider.referral.request.ActorType.*;
import static com.insider.referral.request.RequestEvent.*;
import static com.insider.referral.request.RequestStatus.*;

import java.util.EnumMap;
import java.util.EnumSet;
import java.util.Map;
import java.util.Set;

import org.springframework.http.HttpStatus;

import com.insider.referral.common.ApiException;

/**
 * The explicit transition table for referral requests (spec 6.2). Pure and side-effect free:
 * the service layer handles ownership checks, persistence, history, refunds and notifications.
 * Every transition the server performs goes through {@link #next}.
 */
public final class RequestStateMachine {

    private record Rule(RequestStatus to, Set<ActorType> actors) {}

    private static final Map<RequestStatus, Map<RequestEvent, Rule>> TABLE = new EnumMap<>(RequestStatus.class);

    static {
        for (RequestStatus s : RequestStatus.values()) TABLE.put(s, new EnumMap<>(RequestEvent.class));

        on(REQUESTED, OPEN, UNDER_REVIEW, REFERRER);

        on(UNDER_REVIEW, ACCEPT, ACCEPTED, REFERRER);
        on(UNDER_REVIEW, REJECT, REJECTED, REFERRER);

        on(ACCEPTED, MARK_REFERRED, REFERRED, REFERRER);

        on(REFERRED, MARK_INTERVIEW, INTERVIEW_SCHEDULED, CANDIDATE, REFERRER);
        // no interview: the job seeker says they were rejected, or an admin closes it, or the system once nobody
        // reported one for 2 months
        on(REFERRED, MARK_NOT_SELECTED, NOT_SELECTED, CANDIDATE, SYSTEM, ADMIN);
        // an admin acted on a report: blocking the referrer cancels it, blocking the job seeker ends it as done
        on(REFERRED, CANCEL, CANCELLED, ADMIN);
        for (RequestStatus s : EnumSet.of(ACCEPTED, REFERRED, INTERVIEW_SCHEDULED, PAID)) {
            on(s, CLOSE_AFTER_REPORT, COMPLETED, ADMIN);
        }

        on(INTERVIEW_SCHEDULED, CONFIRM_PAYMENT, PAID, REFERRER, ADMIN);
        // Once there is an interview the job seeker pays: there is no "not selected" after it. Only an admin can
        // cancel one, when a dispute shows the interview never happened (a false claim), and then nothing is due.
        on(INTERVIEW_SCHEDULED, CANCEL, CANCELLED, ADMIN);
        on(PAID, COMPLETE, COMPLETED, SYSTEM, ADMIN);
        // a free referral (price 0): once the interview is confirmed there is nothing to pay, so it's done
        on(INTERVIEW_SCHEDULED, COMPLETE, COMPLETED, SYSTEM, ADMIN);

        for (RequestStatus s : RequestStatus.PRE_REFERRAL) {
            on(s, EXPIRE, EXPIRED, SYSTEM);
            on(s, CLEAR, CLOSED_BY_REFERRER, REFERRER, ADMIN, SYSTEM);
            on(s, DELETE_OPPORTUNITY, OPPORTUNITY_DELETED, REFERRER, ADMIN, SYSTEM);
            on(s, CANCEL, CANCELLED, ADMIN, SYSTEM);
        }
    }

    private static void on(RequestStatus from, RequestEvent event, RequestStatus to, ActorType... actors) {
        TABLE.get(from).put(event, new Rule(to, EnumSet.of(actors[0], actors)));
    }

    private RequestStateMachine() {}

    /**
     * @return the target status
     * @throws ApiException 409 INVALID_TRANSITION if the event isn't allowed from this status,
     *                      403 ACTOR_NOT_ALLOWED if this kind of actor can't trigger it
     */
    public static RequestStatus next(RequestStatus from, RequestEvent event, ActorType actor) {
        Rule rule = TABLE.get(from).get(event);
        if (rule == null) {
            throw new ApiException(HttpStatus.CONFLICT, "INVALID_TRANSITION",
                    "Cannot " + event + " a request that is " + from);
        }
        if (!rule.actors().contains(actor)) {
            throw new ApiException(HttpStatus.FORBIDDEN, "ACTOR_NOT_ALLOWED", actor + " cannot " + event);
        }
        return rule.to();
    }

    public static boolean canApply(RequestStatus from, RequestEvent event, ActorType actor) {
        Rule rule = TABLE.get(from).get(event);
        return rule != null && rule.actors().contains(actor);
    }
}
