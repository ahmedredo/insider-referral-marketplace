package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;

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
import com.insider.referral.request.ReferralRequestRepository;
import com.insider.referral.request.RequestJobs;

/**
 * Before an accepted request closes, only the referrer is asked "Still planning to refer?" and can give it more time;
 * "I can't refer them" closes it. Points never come back. A referred request waits 2 months, with no extensions.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true",
        "app.admin.username=admin_test.local",
        "app.admin.password=admin-pass-123"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class RequestDeadlinesIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired ReferralRequestRepository requests;
    @Autowired RequestJobs jobs;

    @Test
    void theReferrerIsAskedBeforeARequestClosesAndCanGiveItMoreTime() throws Exception {
        String admin = login("admin_test.local", "admin-pass-123");
        String referrer = verifiedReferrer(admin, "dl_ref_test.local", "Deadline Corp", "PLATFORM");
        String cand1 = register("CANDIDATE", "dl_cand1_test.local", "Seeker One", "linkedin.com/in/dl-cand1");
        String cand2 = register("CANDIDATE", "dl_cand2_test.local", "Seeker Two", "linkedin.com/in/dl-cand2");
        long cv1 = body(post(cand1, "/api/v1/candidate/cvs", Map.of("label", "CV", "url", "https://drive.google.com/file/d/dl-cv1/view"))).get("id").asLong();
        long cv2 = body(post(cand2, "/api/v1/candidate/cvs", Map.of("label", "CV", "url", "https://drive.google.com/file/d/dl-cv2/view"))).get("id").asLong();
        long opp = body(post(referrer, "/api/v1/opportunities", opportunity("https://jobs.deadline.test/1", 300))
                .andExpect(status().isCreated())).get("id").asLong();
        long offerId = body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0).get("offerId").asLong();
        long req1 = body(post(cand1, "/api/v1/requests", Map.of("offerId", offerId, "cvId", cv1))).get("id").asLong();
        long req2 = body(post(cand2, "/api/v1/requests", Map.of("offerId", offerId, "cvId", cv2))).get("id").asLong();
        post(referrer, "/api/v1/requests/" + req1 + "/accept", Map.of()).andExpect(status().isOk());
        post(referrer, "/api/v1/requests/" + req2 + "/accept", Map.of()).andExpect(status().isOk());

        // accepted: 21 days to refer, no question yet
        JsonNode accepted = body(get(referrer, "/api/v1/requests/" + req1));
        assertThat(accepted.get("askToExtend").asBoolean()).isFalse();
        assertThat(Duration.between(Instant.now(), Instant.parse(accepted.get("expiresAt").asText())).toDays()).isEqualTo(20);
        post(referrer, "/api/v1/requests/" + req1 + "/extend", Map.of())
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("EXTEND_NOT_AVAILABLE"));

        // 5 days before it closes: the referrer is asked (notification + question), the job seeker isn't
        moveDeadline(req1, Duration.ofDays(5).minusMinutes(30));
        jobs.warnExpiringSoon();
        assertThat(body(get(referrer, "/api/v1/notifications")).toString()).contains("STILL_PLANNING_TO_REFER");
        get(referrer, "/api/v1/requests/" + req1).andExpect(jsonPath("$.askToExtend").value(true));
        get(cand1, "/api/v1/requests/" + req1).andExpect(jsonPath("$.askToExtend").value(false));
        post(cand1, "/api/v1/requests/" + req1 + "/extend", Map.of()).andExpect(status().isForbidden());

        // "Yes, give me more time": 21 more days, the job seeker is told, the question goes away
        Instant before = requests.findById(req1).orElseThrow().getExpiresAt();
        JsonNode extended = body(post(referrer, "/api/v1/requests/" + req1 + "/extend", Map.of()).andExpect(status().isOk()));
        assertThat(Instant.parse(extended.get("expiresAt").asText())).isEqualTo(before.plus(Duration.ofDays(21)));
        assertThat(extended.get("askToExtend").asBoolean()).isFalse();
        assertThat(extended.get("status").asText()).isEqualTo("ACCEPTED");
        assertThat(body(get(cand1, "/api/v1/notifications")).toString()).contains("REFERRAL_TIME_EXTENDED");

        // "I can't refer them": closed, the point isn't given back
        int balance = body(get(cand2, "/api/v1/candidate/points")).get("balance").asInt();
        post(referrer, "/api/v1/requests/" + req2 + "/cannot-refer", Map.of())
                .andExpect(jsonPath("$.status").value("CLOSED_BY_REFERRER"));
        get(cand2, "/api/v1/candidate/points").andExpect(jsonPath("$.balance").value(balance));
        post(referrer, "/api/v1/requests/" + req2 + "/cannot-refer", Map.of()).andExpect(status().isConflict());

        // referred: 2 months for an interview and no "Any news from HR?" for the referrer (the job seeker is asked
        // every week instead, see StatusCheckIntegrationTest)
        post(referrer, "/api/v1/requests/" + req1 + "/referred", Map.of()).andExpect(status().isOk());
        post(referrer, "/api/v1/requests/" + req1 + "/cannot-refer", Map.of()).andExpect(status().isConflict());
        JsonNode referred = body(get(referrer, "/api/v1/requests/" + req1));
        assertThat(Duration.between(Instant.now(), Instant.parse(referred.get("expiresAt").asText())).toDays()).isEqualTo(59);
        moveDeadline(req1, Duration.ofDays(5).minusMinutes(30));
        jobs.warnExpiringSoon();
        assertThat(body(get(referrer, "/api/v1/notifications")).toString()).doesNotContain("ANY_NEWS_FROM_HR");
        get(referrer, "/api/v1/requests/" + req1).andExpect(jsonPath("$.askToExtend").value(false));
        post(referrer, "/api/v1/requests/" + req1 + "/extend", Map.of())
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("EXTEND_NOT_AVAILABLE"));
    }

    private void moveDeadline(long requestId, Duration fromNow) {
        var r = requests.findById(requestId).orElseThrow();
        r.setExpiresAt(Instant.now().plus(fromNow));
        requests.save(r);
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
