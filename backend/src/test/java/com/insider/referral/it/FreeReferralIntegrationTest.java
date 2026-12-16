package com.insider.referral.it;

import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.file.StorageService;

/**
 * Free referrals (price 0): no InstaPay details needed to post, the request still costs a point, and once the interview
 * is confirmed the request is done: no payment, no proof, no commission, no points on hold.
 * Plus the admins' highest price (offer.maxPrice).
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true",
        "app.admin.username=admin_test.local",
        "app.admin.password=admin-pass-123"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class FreeReferralIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;

    @Test
    void aFreeReferralNeedsNoPaymentAfterTheInterview() throws Exception {
        when(storage.presignedGetUrl(anyString(), any())).thenReturn("https://files.local/signed");
        String admin = login("admin_test.local", "admin-pass-123");
        // DIRECT payouts and no InstaPay details: a paid offer would be refused, a free one is fine
        String referrer = verifiedReferrer(admin, "free_ref_test.local", "Free Corp", "DIRECT");
        String candidate = register("CANDIDATE", "free_cand_test.local", "Free Seeker", "linkedin.com/in/free-cand");
        long cv = body(post(candidate, "/api/v1/candidate/cvs", Map.of("label", "CV", "url", "https://drive.google.com/file/d/free-cv/view")))
                .get("id").asLong();

        post(referrer, "/api/v1/opportunities", opportunity("https://jobs.free.test/paid", 300))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("PAYOUT_DETAILS_REQUIRED"));
        long opp = body(post(referrer, "/api/v1/opportunities", opportunity("https://jobs.free.test/1", 0))
                .andExpect(status().isCreated())).get("id").asLong();
        JsonNode offer = body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0);
        long offerId = offer.get("offerId").asLong();
        org.assertj.core.api.Assertions.assertThat(offer.get("price").decimalValue().signum()).isZero();

        // still costs a point
        long req = body(post(candidate, "/api/v1/requests", Map.of("offerId", offerId, "cvId", cv))
                .andExpect(status().isCreated())).get("id").asLong();
        get(candidate, "/api/v1/candidate/points").andExpect(jsonPath("$.balance").value(9));

        post(referrer, "/api/v1/requests/" + req + "/accept", Map.of()).andExpect(jsonPath("$.status").value("ACCEPTED"));
        post(referrer, "/api/v1/requests/" + req + "/referred", Map.of()).andExpect(jsonPath("$.status").value("REFERRED"));
        // the referrer reports the interview: the job seeker still confirms it, but their points are not on hold
        post(referrer, "/api/v1/requests/" + req + "/interview", Map.of()).andExpect(jsonPath("$.status").value("INTERVIEW_SCHEDULED"));
        get(candidate, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(false))
                .andExpect(jsonPath("$.balance").value(9));
        // confirmed: done, nothing to pay
        post(candidate, "/api/v1/requests/" + req + "/interview/confirm", Map.of()).andExpect(jsonPath("$.status").value("COMPLETED"));
        get(candidate, "/api/v1/requests/" + req + "/payment").andExpect(status().isNotFound());
        get(candidate, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(false));

        // a job seeker who says "I got an interview" on a free referral is done at once too
        long opp2 = body(post(referrer, "/api/v1/opportunities", opportunity("https://jobs.free.test/2", 0))).get("id").asLong();
        long offer2 = body(get(null, "/api/v1/opportunities/" + opp2 + "/offers")).get(0).get("offerId").asLong();
        long req2 = body(post(candidate, "/api/v1/requests", Map.of("offerId", offer2, "cvId", cv))).get("id").asLong();
        post(referrer, "/api/v1/requests/" + req2 + "/accept", Map.of());
        post(referrer, "/api/v1/requests/" + req2 + "/referred", Map.of());
        post(candidate, "/api/v1/requests/" + req2 + "/interview", Map.of()).andExpect(jsonPath("$.status").value("COMPLETED"));
        get(candidate, "/api/v1/requests/" + req2 + "/payment").andExpect(status().isNotFound());

        // a free offer turning paid needs the InstaPay details
        mvc.perform(auth(MockMvcRequestBuilders.patch("/api/v1/offers/" + offer2), referrer)
                        .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(Map.of("price", 150))))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("PAYOUT_DETAILS_REQUIRED"));
    }

    @Test
    void theAdminsHighestPriceIsEnforced() throws Exception {
        String admin = login("admin_test.local", "admin-pass-123");
        String referrer = verifiedReferrer(admin, "max_ref_test.local", "Max Corp", "PLATFORM");
        try {
            put(admin, "/api/v1/admin/settings", Map.of("offer.maxPrice", "500")).andExpect(status().isOk());
            get(referrer, "/api/v1/referrer/payout-preview?price=100").andExpect(jsonPath("$.maxPrice").value(500));

            post(referrer, "/api/v1/opportunities", opportunity("https://jobs.max.test/1", 501))
                    .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("PRICE_ABOVE_MAX"))
                    .andExpect(jsonPath("$.message").value("The highest price allowed is 500 EGP"));
            long opp = body(post(referrer, "/api/v1/opportunities", opportunity("https://jobs.max.test/1", 500))
                    .andExpect(status().isCreated())).get("id").asLong();
            long offerId = body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0).get("offerId").asLong();
            mvc.perform(auth(MockMvcRequestBuilders.patch("/api/v1/offers/" + offerId), referrer)
                            .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(Map.of("price", 900))))
                    .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("PRICE_ABOVE_MAX"));

            // lowering the max keeps offers already above it as they are (their price can't be raised further)
            put(admin, "/api/v1/admin/settings", Map.of("offer.maxPrice", "100")).andExpect(status().isOk());
            get(null, "/api/v1/opportunities/" + opp + "/offers").andExpect(jsonPath("$[0].price").value(500));
            // no price given: the default (200) is lowered to the max
            long opp2 = body(post(referrer, "/api/v1/opportunities", opportunity("https://jobs.max.test/2", null))
                    .andExpect(status().isCreated())).get("id").asLong();
            get(null, "/api/v1/opportunities/" + opp2 + "/offers").andExpect(jsonPath("$[0].price").value(100));
        } finally {
            put(admin, "/api/v1/admin/settings", Map.of("offer.maxPrice", "100000")).andExpect(status().isOk());
        }
    }

    @Test
    void iGotAnInterviewOpensTheChatAndAsksTheReferrerToHelpPrepare() throws Exception {
        String admin = login("admin_test.local", "admin-pass-123");
        String referrer = verifiedReferrer(admin, "prep_ref_test.local", "Prep Corp", "PLATFORM");
        String candidate = register("CANDIDATE", "prep_cand_test.local", "Prep Seeker", "linkedin.com/in/prep-cand");
        long cv = body(post(candidate, "/api/v1/candidate/cvs", Map.of("label", "CV", "url", "https://drive.google.com/file/d/prep-cv/view")))
                .get("id").asLong();
        long opp = body(post(referrer, "/api/v1/opportunities", opportunity("https://jobs.prep.test/1", 300))
                .andExpect(status().isCreated())).get("id").asLong();
        long offerId = body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0).get("offerId").asLong();
        long req = body(post(candidate, "/api/v1/requests", Map.of("offerId", offerId, "cvId", cv))).get("id").asLong();
        post(referrer, "/api/v1/requests/" + req + "/accept", Map.of()).andExpect(status().isOk());
        post(referrer, "/api/v1/requests/" + req + "/referred", Map.of()).andExpect(status().isOk());

        // the referrer never wrote: the job seeker can't start the chat
        post(candidate, "/api/v1/requests/" + req + "/chat", Map.of("body", "Any news from HR?"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("CHAT_WAITING_FOR_REFERRER"));

        // "I got an interview, get prep tips": the fee is due, the chat opens and the referrer is asked to help
        post(candidate, "/api/v1/requests/" + req + "/interview", Map.of())
                .andExpect(jsonPath("$.status").value("INTERVIEW_SCHEDULED"))
                .andExpect(jsonPath("$.chatStartedAt").isNotEmpty());
        post(candidate, "/api/v1/requests/" + req + "/chat", Map.of("body", "I have an interview, how should I prepare?"))
                .andExpect(status().isCreated());
        org.assertj.core.api.Assertions.assertThat(body(get(referrer, "/api/v1/notifications")).toString()).contains("INTERVIEW_PREP");
        get(candidate, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(true));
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
