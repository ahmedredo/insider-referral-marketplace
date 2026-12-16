package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.file.StorageService;

/**
 * End-to-end over HTTP against real PostgreSQL (Flyway migrations + Hibernate schema validation):
 * sign-up, LinkedIn verification by admin, opportunity + dedup, anonymity,
 * request lifecycle, points, CLEAR refund and authorization.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true",
        "app.admin.username=admin_test.local",
        "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H",
        "app.jobs.interview-confirm-delay=PT1H"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class ReferralLifecycleIntegrationTest {
    private static final String REFERRER_NAME = "Hidden Referrer Name";

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;

    @Test
    void fullReferralFlow() throws Exception {
        when(storage.presignedGetUrl(anyString(), any())).thenReturn("https://files.local/signed");

        // --- sign up both sides
        String referrer = register("REFERRER", "ref_test.local", REFERRER_NAME, "https://www.linkedin.com/in/ref-one/");
        String candidate = register("CANDIDATE", "cand_test.local", "Cand Idate", "linkedin.com/in/cand-one");

        // duplicate LinkedIn with different formatting is refused
        post(null, "/api/v1/auth/register", Map.of("username", "x_test.local", "password", "password123", "role", "CANDIDATE",
                "fullName", "X", "linkedinUrl", "http://linkedin.com/in/CAND-ONE?x=1"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("LINKEDIN_TAKEN"));

        // --- unverified referrer can't post
        post(referrer, "/api/v1/opportunities", opportunityBody("https://jobs.acme.test/1"))
                .andExpect(status().isForbidden()).andExpect(jsonPath("$.code").value("REFERRER_NOT_VERIFIED"));

        // --- LinkedIn OTP verification, approved by admin
        JsonNode v = body(post(referrer, "/api/v1/referrer/verification", Map.of("companyName", "Acme Corp", "roleTitle", "Backend Engineer"))
                .andExpect(status().isCreated()));
        assertThat(v.get("otp").asText()).matches("\\d{6}");
        String admin = login("admin_test.local", "admin-pass-123");
        JsonNode queue = body(get(admin, "/api/v1/admin/verifications").andExpect(status().isOk()));
        // other tests share the database: find this referrer's code in the queue
        JsonNode mine = null;
        for (JsonNode q : queue) if ("ref_test.local".equals(q.get("username").asText())) mine = q;
        assertThat(mine).isNotNull();
        assertThat(mine.get("otp").asText()).isEqualTo(v.get("otp").asText());
        get(referrer, "/api/v1/admin/verifications").andExpect(status().isForbidden());
        post(admin, "/api/v1/admin/verifications/" + mine.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());

        put(referrer, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "payoutMode", "PLATFORM", "nickname", nick()))
                .andExpect(status().isOk()).andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));

        // --- opportunity + dedup
        long oppId = body(post(referrer, "/api/v1/opportunities", opportunityBody("https://jobs.acme.test/1"))
                .andExpect(status().isCreated())).get("id").asLong();
        post(referrer, "/api/v1/opportunities", opportunityBody("https://JOBS.acme.test/1"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("OPPORTUNITY_EXISTS"));

        // --- public referrer card is anonymous: the nickname, never the real name
        String cards = get(null, "/api/v1/opportunities/" + oppId + "/offers").andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8);
        assertThat(cards).contains("Test Nick").contains("Acme Corp")
                .doesNotContain(REFERRER_NAME).doesNotContain("ref-one").doesNotContain("userId");
        long offerId = json.readTree(cards).get(0).get("offerId").asLong();

        // --- candidate saves CV links and requests
        // CVs are links; with two, the job seeker has to pick one
        long backendCv = body(post(candidate, "/api/v1/candidate/cvs", Map.of("label", "Backend Engineer",
                "url", "https://drive.google.com/file/d/backend-cv/view")).andExpect(status().isCreated())).get("id").asLong();
        post(candidate, "/api/v1/candidate/cvs", Map.of("label", "AI", "url", "https://drive.google.com/file/d/ai-cv/view"))
                .andExpect(status().isCreated());
        post(candidate, "/api/v1/candidate/cvs", Map.of("label", "Bad", "url", "javascript:alert(1)"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_CV_URL"));
        post(candidate, "/api/v1/requests", Map.of("offerId", offerId))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("CV_CHOICE_REQUIRED"));
        JsonNode req = body(post(candidate, "/api/v1/requests", Map.of("offerId", offerId, "cvId", backendCv, "message", "Hi!"))
                .andExpect(status().isCreated()));
        long reqId = req.get("id").asLong();
        assertThat(req.get("status").asText()).isEqualTo("REQUESTED");
        assertThat(req.toString()).doesNotContain(REFERRER_NAME).doesNotContain("ref-one");
        get(candidate, "/api/v1/candidate/points").andExpect(jsonPath("$.balance").value(9));

        post(candidate, "/api/v1/requests", Map.of("offerId", offerId, "cvId", backendCv))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("ACTIVE_REQUEST_EXISTS"));

        // --- referrer sees CV, candidate can't drive referrer steps
        get(referrer, "/api/v1/requests").andExpect(jsonPath("$[0].candidate.cvUrl").value("https://drive.google.com/file/d/backend-cv/view"))
                .andExpect(jsonPath("$[0].candidate.cvLabel").value("Backend Engineer"));
        post(candidate, "/api/v1/requests/" + reqId + "/accept", Map.of()).andExpect(status().isForbidden());

        // --- CLEAR on a second opportunity refunds the point
        long opp2 = body(post(referrer, "/api/v1/opportunities", opportunityBody("https://jobs.acme.test/2"))).get("id").asLong();
        long offer2 = json.readTree(get(null, "/api/v1/opportunities/" + opp2 + "/offers").andReturn().getResponse()
                .getContentAsString()).get(0).get("offerId").asLong();
        long req2 = body(post(candidate, "/api/v1/requests", Map.of("offerId", offer2, "cvId", backendCv))).get("id").asLong();
        get(candidate, "/api/v1/candidate/points").andExpect(jsonPath("$.balance").value(8));
        post(referrer, "/api/v1/offers/" + offer2 + "/clear", Map.of()).andExpect(jsonPath("$.closedRequests").value(1));
        get(candidate, "/api/v1/requests/" + req2).andExpect(jsonPath("$.status").value("CLOSED_BY_REFERRER"));
        get(candidate, "/api/v1/candidate/points").andExpect(jsonPath("$.balance").value(8)); // points never come back
        post(candidate, "/api/v1/requests", Map.of("offerId", offer2, "cvId", backendCv))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("OFFER_CLOSED"));

        // --- lifecycle
        post(referrer, "/api/v1/requests/" + reqId + "/accept", Map.of())
                .andExpect(status().isOk()).andExpect(jsonPath("$.status").value("ACCEPTED"))
                .andExpect(jsonPath("$.payoutMode").value("PLATFORM"));
        post(referrer, "/api/v1/requests/" + reqId + "/referred", Map.of()).andExpect(jsonPath("$.status").value("REFERRED"));
        post(candidate, "/api/v1/requests/" + reqId + "/interview", Map.of()).andExpect(jsonPath("$.status").value("INTERVIEW_SCHEDULED"));
        post(referrer, "/api/v1/requests/" + reqId + "/accept", Map.of())
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("INVALID_TRANSITION"));

        JsonNode hist = body(get(candidate, "/api/v1/requests/" + reqId + "/history").andExpect(status().isOk()));
        assertThat(hist).extracting(h -> h.get("toStatus").asText())
                .containsExactly("REQUESTED", "UNDER_REVIEW", "ACCEPTED", "REFERRED", "INTERVIEW_SCHEDULED");
        assertThat(hist.toString()).doesNotContain("actorId");


        // --- an interview puts the job seeker's points on hold until they pay
        get(candidate, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(true))
                .andExpect(jsonPath("$.balance").value(0)).andExpect(jsonPath("$.lockedRequestId").value(reqId));

        // --- the candidate's notifications for this request are one, always showing the latest step, unread again
        JsonNode notes = body(get(candidate, "/api/v1/notifications").andExpect(status().isOk()));
        java.util.List<JsonNode> forRequest = new java.util.ArrayList<>();
        notes.forEach(n -> {
            if (!"NEW_CHAT_MESSAGE".equals(n.get("type").asText()) && n.get("payloadJson").asText().contains("\"requestId\":" + reqId)) forRequest.add(n);
        });
        assertThat(forRequest).hasSize(1);
        assertThat(forRequest.get(0).hasNonNull("readAt")).isFalse();

        // --- going public later: requests made while anonymous stay anonymous
        put(referrer, "/api/v1/referrer/profile", Map.of("displayMode", "PUBLIC")).andExpect(status().isOk());
        JsonNode old = body(get(candidate, "/api/v1/requests/" + reqId).andExpect(status().isOk()));
        assertThat(old.at("/referrer/anonymous").asBoolean()).isTrue();
        assertThat(old.toString()).doesNotContain(REFERRER_NAME).doesNotContain("ref-one");
        assertThat(body(get(candidate, "/api/v1/requests")).toString()).doesNotContain(REFERRER_NAME);

        // --- a job seeker asking now sees the real name; the rejection feedback shows on the request, contacts masked
        String cand2 = register("CANDIDATE", "cand_two_life.local", "Cand Two", "linkedin.com/in/cand-two-life");
        long cv2 = body(post(cand2, "/api/v1/candidate/cvs", Map.of("label", "CV", "url", "https://drive.google.com/file/d/c2/view"))
                .andExpect(status().isCreated())).get("id").asLong();
        long reqB = body(post(cand2, "/api/v1/requests", Map.of("offerId", offerId, "cvId", cv2)).andExpect(status().isCreated()))
                .get("id").asLong();
        get(cand2, "/api/v1/requests/" + reqB).andExpect(jsonPath("$.referrer.displayName").value(REFERRER_NAME))
                .andExpect(jsonPath("$.rejectionFeedback").doesNotExist());
        post(referrer, "/api/v1/requests/" + reqB + "/reject",
                Map.of("reason", "CV_NEEDS_IMPROVEMENT", "feedback", "Add your projects, then mail me at me@acme.test"))
                .andExpect(status().isOk());
        JsonNode rejected = body(get(cand2, "/api/v1/requests/" + reqB));
        assertThat(rejected.get("rejectionReason").asText()).isEqualTo("CV_NEEDS_IMPROVEMENT");
        assertThat(rejected.get("rejectionFeedback").asText()).contains("Add your projects").doesNotContain("me@acme.test");
    }

    // ------------------------------------------------------------------ helpers

    private static Map<String, Object> opportunityBody(String link) {
        return Map.of("title", "Senior Backend Engineer", "jobLink", link, "specialization", "backend-development",
                "seniority", "SENIOR", "location", "Cairo", "capacity", 5);
    }

    private String register(String role, String username, String name, String linkedin) throws Exception {
        JsonNode r = body(post(null, "/api/v1/auth/register", Map.of("username", username, "password", "password123",
                "role", role, "fullName", name, "linkedinUrl", linkedin)).andExpect(status().isCreated()));
        return r.get("accessToken").asText();
    }

    private String login(String username, String password) throws Exception {
        return body(post(null, "/api/v1/auth/login", Map.of("username", username, "password", password))
                .andExpect(status().isOk())).get("accessToken").asText();
    }



    private ResultActions post(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post(url), token)
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions put(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put(url), token)
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get(url), token));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }

    private JsonNode body(ResultActions r) throws Exception {
        return json.readTree(r.andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8));
    }

    private static final java.util.concurrent.atomic.AtomicInteger NICK = new java.util.concurrent.atomic.AtomicInteger();

    private static String nick() { return "Test Nick " + NICK.incrementAndGet() + " " + System.nanoTime() % 100000; }
}
