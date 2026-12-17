package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import java.util.function.Consumer;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.request.ReferralRequest;
import com.insider.referral.request.ReferralRequestRepository;
import com.insider.referral.request.RequestJobs;
import com.insider.referral.request.StatusChecks;

/**
 * Referred to HR: the job seeker is asked "Any news from the company?" every 7 days (interview / not yet / rejected)
 * for 2 months. Paid referral: a reminder after a day, and after 2 days unanswered no new requests until they answer.
 * Free referral: asked, never locked. Only "I got an interview" reaches the referrer. An interview the referrer
 * reported never turns into a "yes" by itself: the job seeker is reminded every 2 days and stays on hold.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true",
        "app.admin.username=admin_sc_test.local",
        "app.admin.password=admin-pass-123",
        "app.jobs.status-check-delay=PT1000H"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class StatusCheckIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired ReferralRequestRepository requests;
    @Autowired RequestJobs jobs;
    @Autowired StatusChecks checks;

    String admin, referrer;

    @Test
    void theJobSeekerIsAskedEveryWeekAndOnlyAnInterviewReachesTheReferrer() throws Exception {
        admin = login("admin_sc_test.local", "admin-pass-123");
        referrer = verifiedReferrer(admin, "sc_ref_test.local", "Status Corp", "PLATFORM");
        String cand = candidate("sc_cand1");

        // ---- referred: 2 months, the first question in 7 days, nothing yet
        long req = referredRequest(cand, "https://jobs.status.test/1", 300);
        JsonNode view = body(get(cand, "/api/v1/requests/" + req));
        assertThat(Duration.between(Instant.now(), Instant.parse(view.get("expiresAt").asText())).toDays()).isEqualTo(59);
        assertThat(view.get("statusCheck").asBoolean()).isFalse();
        ReferralRequest r = requests.findById(req).orElseThrow();
        assertThat(Duration.between(Instant.now(), r.getStatusCheckNextAt()).toHours()).isBetween(167L, 168L);
        checks.run();
        assertThat(notifs(cand)).doesNotContain("STATUS_CHECK");

        // ---- a week later: the job seeker is asked (alert + card); the referrer gets nothing and sees nothing
        String referrerBefore = notifs(referrer);
        change(req, x -> x.setStatusCheckNextAt(Instant.now().minusSeconds(60)));
        checks.run();
        checks.run(); // twice: still one question
        assertThat(notifs(cand)).contains("\"STATUS_CHECK\"").contains("Status Corp");
        view = body(get(cand, "/api/v1/requests/" + req));
        assertThat(view.get("statusCheck").asBoolean()).isTrue();
        assertThat(Duration.between(Instant.now(), Instant.parse(view.get("statusCheckLocksAt").asText())).toHours()).isBetween(47L, 48L);
        get(referrer, "/api/v1/requests/" + req).andExpect(jsonPath("$.statusCheck").value(false));
        assertThat(notifs(referrer)).isEqualTo(referrerBefore);
        get(cand, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(false));

        // ---- only the job seeker answers
        // (the referrer is turned away like a stranger: only the request's job seeker can answer)
        post(referrer, "/api/v1/requests/" + req + "/status-check", Map.of("answer", "NOT_YET")).andExpect(status().is4xxClientError());
        String other = candidate("sc_cand_other");
        post(other, "/api/v1/requests/" + req + "/status-check", Map.of("answer", "NOT_YET")).andExpect(status().isNotFound());
        post(cand, "/api/v1/requests/" + req + "/status-check", Map.of()).andExpect(status().isBadRequest());

        // ---- a day without an answer: one reminder; not locked yet
        change(req, x -> x.setStatusCheckAskedAt(Instant.now().minus(Duration.ofHours(25))));
        checks.run();
        assertThat(notifs(cand)).contains("STATUS_CHECK_REMINDER");
        assertThat(requests.findById(req).orElseThrow().isStatusCheckReminded()).isTrue();
        get(cand, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(false));

        // ---- 2 days without an answer: no new requests until they answer
        change(req, x -> x.setStatusCheckAskedAt(Instant.now().minus(Duration.ofHours(49))));
        get(cand, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(true))
                .andExpect(jsonPath("$.lockReason").value("STATUS_CHECK")).andExpect(jsonPath("$.lockedRequestId").value(req));
        long otherOffer = offer("https://jobs.status.test/other", 200);
        post(cand, "/api/v1/requests", Map.of("offerId", otherOffer, "cvId", cv(cand)))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("STATUS_CHECK_UNANSWERED"));

        // ---- "Not yet": unlocked, asked again in a week, the referrer hears nothing
        view = body(post(cand, "/api/v1/requests/" + req + "/status-check", Map.of("answer", "NOT_YET")).andExpect(status().isOk()));
        assertThat(view.get("status").asText()).isEqualTo("REFERRED");
        assertThat(view.get("statusCheck").asBoolean()).isFalse();
        r = requests.findById(req).orElseThrow();
        assertThat(r.getStatusCheckAskedAt()).isNull();
        assertThat(r.isStatusCheckReminded()).isFalse();
        assertThat(Duration.between(Instant.now(), r.getStatusCheckNextAt()).toHours()).isBetween(167L, 168L);
        get(cand, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(false));
        post(cand, "/api/v1/requests/" + req + "/status-check", Map.of("answer", "NOT_YET"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("NOTHING_TO_ANSWER"));
        assertThat(notifs(referrer)).isEqualTo(referrerBefore);
        post(cand, "/api/v1/requests", Map.of("offerId", otherOffer, "cvId", cv(cand))).andExpect(status().isCreated());

        // ---- the next week: "I got an interview" -> the referrer is told; the fee is due (points on hold for it)
        change(req, x -> x.setStatusCheckNextAt(Instant.now().minusSeconds(60)));
        checks.run();
        view = body(post(cand, "/api/v1/requests/" + req + "/status-check", Map.of("answer", "INTERVIEW")).andExpect(status().isOk()));
        assertThat(view.get("status").asText()).isEqualTo("INTERVIEW_SCHEDULED");
        assertThat(view.get("statusCheck").asBoolean()).isFalse();
        assertThat(notifs(referrer)).isNotEqualTo(referrerBefore).contains("INTERVIEW_PREP");
        get(cand, "/api/v1/candidate/points").andExpect(jsonPath("$.lockReason").value("PAYMENT"));
        r = requests.findById(req).orElseThrow();
        assertThat(r.getStatusCheckNextAt()).isNull();
        assertThat(r.getStatusCheckAskedAt()).isNull();
        post(cand, "/api/v1/requests/" + req + "/status-check", Map.of("answer", "INTERVIEW"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("NOTHING_TO_ANSWER"));
    }

    @Test
    void rejectedClosesQuietlyFreeIsNeverLockedAndTwoMonthsCloseIt() throws Exception {
        admin = login("admin_sc_test.local", "admin-pass-123");
        referrer = verifiedReferrer(admin, "sc_ref2_test.local", "Quiet Corp", "PLATFORM");

        // ---- "I was rejected": closed as not selected, nothing due, the referrer gets no alert
        String cand = candidate("sc_cand2");
        long req = referredRequest(cand, "https://jobs.quiet.test/1", 300);
        change(req, x -> x.setStatusCheckNextAt(Instant.now().minusSeconds(60)));
        checks.run();
        String referrerBefore = notifs(referrer);
        JsonNode view = body(post(cand, "/api/v1/requests/" + req + "/status-check", Map.of("answer", "REJECTED")).andExpect(status().isOk()));
        assertThat(view.get("status").asText()).isEqualTo("NOT_SELECTED");
        assertThat(notifs(referrer)).isEqualTo(referrerBefore);
        get(cand, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(false));
        assertThat(body(get(cand, "/api/v1/requests/" + req + "/history")).toString()).contains("SEEKER_REJECTED");
        // "rejected" (like "interview") works any time while referred, not only when asked
        long req2 = referredRequest(cand, "https://jobs.quiet.test/2", 300);
        post(cand, "/api/v1/requests/" + req2 + "/status-check", Map.of("answer", "REJECTED"))
                .andExpect(jsonPath("$.status").value("NOT_SELECTED"));

        // ---- free referral: asked, but no reminder, no lock, no deadline on the card
        String freeCand = candidate("sc_cand3");
        long free = referredRequest(freeCand, "https://jobs.quiet.test/free", 0);
        change(free, x -> x.setStatusCheckNextAt(Instant.now().minusSeconds(60)));
        checks.run();
        assertThat(notifs(freeCand)).contains("STATUS_CHECK");
        change(free, x -> x.setStatusCheckAskedAt(Instant.now().minus(Duration.ofDays(5))));
        checks.run();
        assertThat(notifs(freeCand)).doesNotContain("STATUS_CHECK_REMINDER");
        view = body(get(freeCand, "/api/v1/requests/" + free));
        assertThat(view.get("statusCheck").asBoolean()).isTrue();
        assertThat(view.path("statusCheckLocksAt").isMissingNode() || view.get("statusCheckLocksAt").isNull()).isTrue();
        get(freeCand, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(false));
        post(freeCand, "/api/v1/requests", Map.of("offerId", offer("https://jobs.quiet.test/free2", 0), "cvId", cv(freeCand)))
                .andExpect(status().isCreated());

        // ---- 2 months with no interview: closed as not selected by the system, the question goes away
        String cand4 = candidate("sc_cand4");
        long old = referredRequest(cand4, "https://jobs.quiet.test/old", 300);
        change(old, x -> x.setStatusCheckNextAt(Instant.now().minusSeconds(60)));
        checks.run();
        change(old, x -> x.setExpiresAt(Instant.now().minusSeconds(60)));
        jobs.expireStale();
        view = body(get(cand4, "/api/v1/requests/" + old));
        assertThat(view.get("status").asText()).isEqualTo("NOT_SELECTED");
        assertThat(view.get("statusCheck").asBoolean()).isFalse();
        get(cand4, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(false));
    }

    @Test
    void anInterviewTheReferrerReportedIsNeverAcceptedByItself() throws Exception {
        admin = login("admin_sc_test.local", "admin-pass-123");
        referrer = verifiedReferrer(admin, "sc_ref3_test.local", "Claim Corp", "PLATFORM");
        String cand = candidate("sc_cand5");
        long req = referredRequest(cand, "https://jobs.claim.test/1", 300);
        post(referrer, "/api/v1/requests/" + req + "/interview", Map.of()).andExpect(jsonPath("$.status").value("INTERVIEW_SCHEDULED"));
        assertThat(notifs(cand)).contains("INTERVIEW_CONFIRM_NEEDED");
        get(cand, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(true)).andExpect(jsonPath("$.lockReason").value("PAYMENT"));
        // no weekly question once there's an interview
        assertThat(requests.findById(req).orElseThrow().getStatusCheckNextAt()).isNull();

        // within 2 days: no reminder
        checks.run();
        assertThat(requests.findById(req).orElseThrow().getInterviewRemindedAt()).isNull();

        // 2 days later: reminded (the alert comes back unread); not again the same day
        change(req, x -> x.setInterviewClaimedAt(Instant.now().minus(Duration.ofHours(49))));
        markAllRead(cand);
        checks.run();
        Instant reminded = requests.findById(req).orElseThrow().getInterviewRemindedAt();
        assertThat(reminded).isNotNull();
        assertThat(body(get(cand, "/api/v1/notifications/unread-count")).get("count").asLong()).isPositive();
        checks.run();
        assertThat(requests.findById(req).orElseThrow().getInterviewRemindedAt()).isEqualTo(reminded);

        // months later, every job run: still waiting for the job seeker, still on hold; nothing decided for them
        change(req, x -> { x.setInterviewClaimedAt(Instant.now().minus(Duration.ofDays(90))); x.setInterviewRemindedAt(Instant.now().minus(Duration.ofDays(3))); });
        jobs.expireStale();
        jobs.warnExpiringSoon();
        checks.run();
        JsonNode view = body(get(cand, "/api/v1/requests/" + req));
        assertThat(view.get("status").asText()).isEqualTo("INTERVIEW_SCHEDULED");
        assertThat(view.get("awaitingInterviewConfirm").asBoolean()).isTrue();
        get(cand, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(true));
        post(cand, "/api/v1/requests", Map.of("offerId", offer("https://jobs.claim.test/2", 200), "cvId", cv(cand)))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("POINTS_LOCKED_PAYMENT_DUE"));
        // it isn't referred any more: the "Any news?" answers don't apply
        post(cand, "/api/v1/requests/" + req + "/status-check", Map.of("answer", "REJECTED"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("NOTHING_TO_ANSWER"));
    }

    // ------------------------------------------------------------------ scenario helpers

    private void change(long id, Consumer<ReferralRequest> c) {
        ReferralRequest r = requests.findById(id).orElseThrow();
        c.accept(r);
        requests.save(r);
    }

    private String notifs(String token) throws Exception {
        return body(get(token, "/api/v1/notifications")).toString();
    }

    private void markAllRead(String token) throws Exception {
        post(token, "/api/v1/notifications/read-all", Map.of());
    }

    private final Map<String, Long> cvs = new HashMap<>();

    private String candidate(String name) throws Exception {
        String token = register("CANDIDATE", name + "_test.local", "Seeker " + name, "linkedin.com/in/" + name.replace('_', '-'));
        cvs.put(token, body(post(token, "/api/v1/candidate/cvs", Map.of("label", "CV",
                "url", "https://drive.google.com/file/d/" + name + "/view"))).get("id").asLong());
        return token;
    }

    private long cv(String token) { return cvs.get(token); }

    private long offer(String link, int price) throws Exception {
        long opp = body(post(referrer, "/api/v1/opportunities", opportunity(link, price)).andExpect(status().isCreated())).get("id").asLong();
        return body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0).get("offerId").asLong();
    }

    private long referredRequest(String cand, String link, int price) throws Exception {
        long req = body(post(cand, "/api/v1/requests", Map.of("offerId", offer(link, price), "cvId", cv(cand)))
                .andExpect(status().isCreated())).get("id").asLong();
        post(referrer, "/api/v1/requests/" + req + "/accept", Map.of()).andExpect(status().isOk());
        post(referrer, "/api/v1/requests/" + req + "/referred", Map.of()).andExpect(jsonPath("$.status").value("REFERRED"));
        return req;
    }

    // ------------------------------------------------------------------ helpers

    private String verifiedReferrer(String admin, String username, String company, String payoutMode) throws Exception {
        String referrer = register("REFERRER", username, "Ref " + username, "https://www.linkedin.com/in/" + username.replace('.', '-') + "/");
        JsonNode v = body(post(referrer, "/api/v1/referrer/verification", Map.of("companyName", company, "roleTitle", "Engineer"))
                .andExpect(status().isCreated()));
        for (JsonNode q : body(get(admin, "/api/v1/admin/verifications"))) {
            if (username.equals(q.get("username").asText())) {
                post(admin, "/api/v1/admin/verifications/" + q.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());
            }
        }
        put(referrer, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "payoutMode", payoutMode,
                "nickname", "Free Nick " + System.nanoTime() % 1000000)).andExpect(status().isOk())
                .andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));
        org.assertj.core.api.Assertions.assertThat(v.get("otp").asText()).matches("\\d{6}");
        return referrer;
    }

    private static Map<String, Object> opportunity(String link, Integer price) {
        Map<String, Object> m = new HashMap<>(Map.of("title", "Backend Engineer", "jobLink", link,
                "specialization", "backend-development", "seniority", "SENIOR", "location", "Cairo", "capacity", 5));
        if (price != null) m.put("price", price);
        return m;
    }

    private String register(String role, String username, String name, String linkedin) throws Exception {
        return body(post(null, "/api/v1/auth/register", Map.of("username", username, "password", "password123",
                "role", role, "fullName", name, "linkedinUrl", linkedin)).andExpect(status().isCreated())).get("accessToken").asText();
    }

    private String login(String username, String password) throws Exception {
        return body(post(null, "/api/v1/auth/login", Map.of("username", username, "password", password))
                .andExpect(status().isOk())).get("accessToken").asText();
    }

    private ResultActions post(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.post(url), token)
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions put(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.put(url), token)
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.get(url), token));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }

    private JsonNode body(ResultActions r) throws Exception {
        return json.readTree(r.andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8));
    }
}
