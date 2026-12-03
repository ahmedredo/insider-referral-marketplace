package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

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

/** The candidate limit: N in total (stays full), or N at a time (a referral frees a spot for the next). */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.admin.username=admin_capacity.test", "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class CapacityModeIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;
    private int seq;

    @Test
    void inTotalOrAtATime() throws Exception {
        String admin = body(post(null, "/api/v1/auth/login", Map.of("username", "admin_capacity.test", "password", "admin-pass-123"))).get("accessToken").asText();
        String ref = verifiedReferrer(admin);

        // ---- "in total": 2 candidates, then no more, even after referring one
        long total = offerOn(post(ref, null), ref);
        assertThat(card(total).get("capacityMode").asText()).isEqualTo("TOTAL");
        long a = acceptNew(ref, total), b = acceptNew(ref, total);
        assertThat(card(total).get("status").asText()).isEqualTo("FULL");
        post(ref, "/api/v1/requests/" + a + "/referred", Map.of()).andExpect(status().isOk());
        assertThat(card(total).get("status").asText()).isEqualTo("FULL");
        post(candidate(), "/api/v1/requests", Map.of("offerId", total)).andExpect(status().isConflict());

        // ---- "at a time": 2 in progress; referring one opens a spot for the next
        long atATime = offerOn(post(ref, "AT_A_TIME"), ref);
        assertThat(card(atATime).get("capacityMode").asText()).isEqualTo("AT_A_TIME");
        long c = acceptNew(ref, atATime);
        acceptNew(ref, atATime);
        assertThat(card(atATime).get("status").asText()).isEqualTo("FULL");
        String waiting = candidate();
        post(waiting, "/api/v1/requests", Map.of("offerId", atATime)).andExpect(status().isConflict());       // no spot now
        post(ref, "/api/v1/requests/" + c + "/referred", Map.of()).andExpect(status().isOk());
        JsonNode reopened = card(atATime);
        assertThat(reopened.get("status").asText()).isEqualTo("OPEN");
        assertThat(reopened.get("remainingCapacity").asInt()).isEqualTo(1);
        long d = body(post(waiting, "/api/v1/requests", Map.of("offerId", atATime)).andExpect(status().isCreated())).get("id").asLong();
        post(ref, "/api/v1/requests/" + d + "/accept", Map.of()).andExpect(status().isOk());
        assertThat(card(atATime).get("status").asText()).isEqualTo("FULL");

        // ---- switching mode recounts: the "in total" offer has 1 in progress (b) and 1 referred (a)
        JsonNode switched = body(patch(ref, "/api/v1/offers/" + total, Map.of("capacityMode", "AT_A_TIME")).andExpect(status().isOk()));
        assertThat(switched.get("status").asText()).isEqualTo("OPEN");                                       // only b counts now
        assertThat(switched.get("remainingCapacity").asInt()).isEqualTo(1);
        patch(ref, "/api/v1/offers/" + total, Map.of("capacityMode", "TOTAL", "capacity", 1))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("CAPACITY_TOO_LOW"));  // a and b both count
        assertThat(b).isPositive();
    }

    // ------------------------------------------------------------------ helpers

    private long post(String ref, String mode) throws Exception {
        Map<String, Object> m = new HashMap<>(Map.of("title", "Site Engineer", "specialization", "civil-engineering", "capacity", 2,
                "jobLink", "https://jobs.capacity.test/" + (++seq) + "/" + System.nanoTime()));
        if (mode != null) m.put("capacityMode", mode);
        return body(post(ref, "/api/v1/opportunities", m).andExpect(status().isCreated())).get("id").asLong();
    }

    private long offerOn(long opp, String ref) throws Exception {
        long offer = body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0).get("offerId").asLong();
        jobOf.put(offer, opp);
        return offer;
    }

    /** offer id → its job, to read the public offer card. */
    private final Map<Long, Long> jobOf = new HashMap<>();

    private JsonNode card(long offerId) throws Exception {
        for (JsonNode c : body(get(null, "/api/v1/opportunities/" + jobOf.get(offerId) + "/offers"))) {
            if (c.get("offerId").asLong() == offerId) return c;
        }
        throw new AssertionError("no offer " + offerId);
    }

    private long acceptNew(String ref, long offerId) throws Exception {
        long req = body(post(candidate(), "/api/v1/requests", Map.of("offerId", offerId)).andExpect(status().isCreated())).get("id").asLong();
        post(ref, "/api/v1/requests/" + req + "/accept", Map.of()).andExpect(status().isOk());
        return req;
    }

    private String candidate() throws Exception {
        int n = ++seq;
        String t = body(post(null, "/api/v1/auth/register", Map.of("username", ("cand" + n + "@capacity.test").replace("@", "_"), "password", "password123",
                "role", "CANDIDATE", "fullName", "Cand " + n, "linkedinUrl", "linkedin.com/in/capacity-cand-" + n))).get("accessToken").asText();
        post(t, "/api/v1/candidate/cvs", Map.of("label", "CV", "url", "https://drive.google.com/file/d/c" + n + "/view")).andExpect(status().isCreated());
        return t;
    }

    private String verifiedReferrer(String admin) throws Exception {
        int n = ++seq;
        String email = "ref" + n + "@capacity.test";
        String t = body(post(null, "/api/v1/auth/register", Map.of("username", (email).replace("@", "_"), "password", "password123", "role", "REFERRER",
                "fullName", "Ref " + n, "linkedinUrl", "linkedin.com/in/capacity-ref-" + n))).get("accessToken").asText();
        post(t, "/api/v1/referrer/verification", Map.of("companyName", "Capacity Co", "roleTitle", "Engineer")).andExpect(status().isCreated());
        for (JsonNode v : body(get(admin, "/api/v1/admin/verifications"))) {
            if (v.get("username").asText().equals((email).replace("@", "_"))) post(admin, "/api/v1/admin/verifications/" + v.get("id").asLong() + "/approve", Map.of());
        }
        put(t, "/api/v1/referrer/profile", Map.of("displayMode", "PUBLIC", "payoutMode", "PLATFORM")).andExpect(status().isOk());
        return t;
    }

    private JsonNode body(ResultActions r) throws Exception {
        return json.readTree(r.andReturn().getResponse().getContentAsString());
    }

    private ResultActions post(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.post(url), token).contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions put(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.put(url), token).contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions patch(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.patch(url), token).contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.get(url), token));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }
}
