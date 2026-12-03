package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;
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
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.file.StorageService;

/**
 * Posting an opportunity: post details (internal roles, employment type, work mode, deadline) and who is
 * told about it: verified colleagues at the same company and candidates interested in the company.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true",
        "app.admin.username=admin_post.test",
        "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H",
        "app.jobs.interview-confirm-delay=PT1H"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class OpportunityPostIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired javax.sql.DataSource dataSource;
    @MockBean StorageService storage;

    @Test
    void postDetailsAndWhoIsNotified() throws Exception {
        when(storage.presignedGetUrl(anyString(), any())).thenReturn("https://files.local/signed");
        String admin = token(post(null, "/api/v1/auth/login", Map.of("username", "admin_post.test", "password", "admin-pass-123")));

        String poster = verifiedReferrer(admin, "poster@post.test", "Umbrella");
        String colleague = verifiedReferrer(admin, "colleague@post.test", "Umbrella");
        String elsewhere = verifiedReferrer(admin, "elsewhere@post.test", "Other Corp");
        long umbrella = body(get(poster, "/api/v1/referrer/profile")).get("companyId").asLong();

        String fan = candidate("fan@post.test");                 // wants to work at Umbrella
        put(fan, "/api/v1/candidate/interests", Map.of("interests", List.of(Map.of("companyId", umbrella)))).andExpect(status().isOk());
        String dataPerson = candidate("data@post.test");         // only interested in data roles
        put(dataPerson, "/api/v1/candidate/interests", Map.of("interests", List.of(Map.of("field", "data-and-ai")))).andExpect(status().isOk());
        String techFan = candidate("tech@post.test");            // follows a technology: whole word, any case
        put(techFan, "/api/v1/candidate/interests", Map.of("interests", List.of(Map.of("keyword", "kubernetes")))).andExpect(status().isOk());
        String javaFan = candidate("java@post.test");            // "java" is not "JavaScript"
        put(javaFan, "/api/v1/candidate/interests", Map.of("interests", List.of(Map.of("keyword", "Java")))).andExpect(status().isOk());
        String dataAtUmbrella = candidate("combo@post.test");    // data roles AT Umbrella: both must match
        put(dataAtUmbrella, "/api/v1/candidate/interests", Map.of("interests", List.of(Map.of("field", "data-and-ai", "companyId", umbrella))))
                .andExpect(status().isOk());
        put(javaFan, "/api/v1/candidate/interests", Map.of("interests", List.of(Map.of("keyword", "<b>"))))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_KEYWORD"));
        put(javaFan, "/api/v1/candidate/interests", Map.of("interests", List.of(Map.of("seniority", "SENIOR"))))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INTEREST_EMPTY"));
        // the poster is also job hunting and interested in their own company: no notification about their own post
        String posterAsCandidate = json.readTree(post(poster, "/api/v1/auth/switch-role", Map.of("role", "CANDIDATE"))
                .andReturn().getResponse().getContentAsString()).get("accessToken").asText();
        put(posterAsCandidate, "/api/v1/candidate/interests", Map.of("interests", List.of(Map.of("companyId", umbrella)))).andExpect(status().isOk());
        poster = json.readTree(post(posterAsCandidate, "/api/v1/auth/switch-role", Map.of("role", "REFERRER"))
                .andReturn().getResponse().getContentAsString()).get("accessToken").asText();

        // the job link is optional on every post; a deadline can't be in the past
        post(poster, "/api/v1/opportunities", Map.of("title", "Platform Engineer", "specialization", "software-engineering", "capacity", 2,
                "internal", true, "applicationDeadline", LocalDate.now().minusDays(3).toString()))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("DEADLINE_IN_PAST"));

        // an internal role without a link, with the new details
        Map<String, Object> internal = new HashMap<>(Map.of("title", "Platform Engineer", "specialization", "software-engineering", "capacity", 2,
                "internal", true, "employmentType", "FULL_TIME", "workMode", "HYBRID",
                "description", "Run our Kubernetes clusters. JavaScript is a plus."));
        internal.put("applicationDeadline", LocalDate.now().plusDays(10).toString());
        JsonNode opp = body(post(poster, "/api/v1/opportunities", internal).andExpect(status().isCreated()));
        long oppId = opp.get("id").asLong();
        assertThat(opp.get("internal").asBoolean()).isTrue();
        assertThat(opp.get("employmentType").asText()).isEqualTo("FULL_TIME");
        assertThat(opp.get("workMode").asText()).isEqualTo("HYBRID");
        assertThat(opp.get("deadlinePassed").asBoolean()).isFalse();
        post(poster, "/api/v1/opportunities", Map.of("title", "x", "specialization", "software-engineering", "capacity", 1, "workMode", "MOON"))
                .andExpect(status().isBadRequest());

        // who was told
        assertThat(types(colleague)).containsExactly("NEW_OPPORTUNITY_IN_COMPANY");
        assertThat(body(get(colleague, "/api/v1/notifications")).get(0).get("payloadJson").asText()).contains("?join=1");
        assertThat(types(fan)).containsExactly("NEW_OPPORTUNITY_MATCH");
        assertThat(types(techFan)).containsExactly("NEW_OPPORTUNITY_MATCH");
        assertThat(types(javaFan)).isEmpty();
        assertThat(types(dataAtUmbrella)).isEmpty();
        assertThat(types(dataPerson)).isEmpty();
        assertThat(types(elsewhere)).isEmpty();
        assertThat(types(dataPerson)).isEmpty();
        assertThat(types(poster)).doesNotContain("NEW_OPPORTUNITY_MATCH", "NEW_OPPORTUNITY_IN_COMPANY");

        // the colleague can add their own offer
        post(colleague, "/api/v1/opportunities/" + oppId + "/offers", Map.of("price", 150, "capacity", 2)).andExpect(status().isCreated());

        // after the deadline no new requests
        long offer = body(get(null, "/api/v1/opportunities/" + oppId + "/offers")).get(0).get("offerId").asLong();
        try (var c = dataSource.getConnection();
             var st = c.prepareStatement("update opportunities set application_deadline = current_date - 1 where id = ?")) {
            st.setLong(1, oppId);
            st.executeUpdate();
        }
        get(null, "/api/v1/opportunities/" + oppId).andExpect(jsonPath("$.deadlinePassed").value(true));
        post(fan, "/api/v1/requests", Map.of("offerId", offer))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("DEADLINE_PASSED"));

        // a public role needs its job link; an internal one doesn't (and keeps none)
        post(elsewhere, "/api/v1/opportunities", Map.of("title", "Backend Engineer", "specialization", "software-engineering", "capacity", 1))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("JOB_LINK_REQUIRED"));
        JsonNode internalPost = body(post(elsewhere, "/api/v1/opportunities", Map.of("title", "Backend Engineer", "specialization",
                "software-engineering", "capacity", 1, "internal", true, "jobLink", "https://jobs.example.com/x")).andExpect(status().isCreated()));
        assertThat(internalPost.get("internal").asBoolean()).isTrue();
        assertThat(internalPost.hasNonNull("jobLink")).isFalse();
    }

    // ------------------------------------------------------------------ helpers

    private List<String> types(String token) throws Exception {
        List<String> out = new java.util.ArrayList<>();
        for (JsonNode n : body(get(token, "/api/v1/notifications"))) {
            String t = n.get("type").asText();
            if (t.startsWith("NEW_OPPORTUNITY")) out.add(t);
        }
        return out;
    }

    private String verifiedReferrer(String admin, String email, String company) throws Exception {
        String t = token(post(null, "/api/v1/auth/register", Map.of("username", email.replace("@", "_"), "password", "password123", "role", "REFERRER",
                "fullName", "Ref " + email, "linkedinUrl", "linkedin.com/in/" + email.replace("@", "-").replace(".", "-"))));
        post(t, "/api/v1/referrer/verification", Map.of("companyName", company, "roleTitle", "Engineer")).andExpect(status().isCreated());
        for (JsonNode v : body(get(admin, "/api/v1/admin/verifications"))) {
            if (v.get("username").asText().equals(email.replace("@", "_"))) {
                post(admin, "/api/v1/admin/verifications/" + v.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());
            }
        }
        put(t, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "payoutMode", "PLATFORM", "nickname", nick()))
                .andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));
        return t;
    }

    private String candidate(String email) throws Exception {
        String t = token(post(null, "/api/v1/auth/register", Map.of("username", email.replace("@", "_"), "password", "password123", "role", "CANDIDATE",
                "fullName", "Cand " + email, "linkedinUrl", "linkedin.com/in/" + email.replace("@", "-").replace(".", "-"))));
        post(t, "/api/v1/candidate/cvs", Map.of("label", "Backend", "url", "https://drive.google.com/file/d/test-cv/view")).andExpect(status().isCreated());
        return t;
    }

    private String token(ResultActions r) throws Exception {
        return body(r.andExpect(status().is2xxSuccessful())).get("accessToken").asText();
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

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.get(url), token));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }

    private static final java.util.concurrent.atomic.AtomicInteger NICK = new java.util.concurrent.atomic.AtomicInteger();

    private static String nick() { return "Test Nick " + NICK.incrementAndGet() + " " + System.nanoTime() % 100000; }
}
