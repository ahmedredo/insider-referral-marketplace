package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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

/** VERIFICATION_TEST_AUTO_APPROVE (local-network testing): LinkedIn and work checks approve themselves when started. */
@SpringBootTest(properties = {"app.verification.test-auto-approve=true", "app.accounts.auto-approve=true",
        "app.admin.username=admin_autoverify.test", "app.admin.password=admin-pass-123"})
@AutoConfigureMockMvc
@Import({TestDatabase.class, TestMailbox.class})
class VerificationTestAutoApproveIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;

    @Test
    void workCheckIsApprovedAtOnce() throws Exception {
        String rami = register("rami_autoverify", "REFERRER", "Rami Autoverify");
        post(rami, "/api/v1/referrer/verification", Map.of("companyName", "Autoverify Co", "roleTitle", "Engineer",
                "linkedinUrl", "linkedin.com/in/rami-autoverify")).andExpect(status().isCreated())
                .andExpect(jsonPath("$.status").value("APPROVED"));
        get(rami, "/api/v1/referrer/profile").andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));
        assertThat(body(get(rami, "/api/v1/me")).get("linkedinStatus").asText()).isEqualTo("VERIFIED");
    }

    @Test
    void linkedinCheckIsApprovedAtOnce() throws Exception {
        String nour = register("nour_autoverify", "CANDIDATE", "Nour Autoverify");
        put(nour, "/api/v1/me/linkedin", Map.of("linkedinUrl", "linkedin.com/in/nour-autoverify")).andExpect(status().isOk());
        post(nour, "/api/v1/me/linkedin/verification", Map.of()).andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("VERIFIED"));
    }

    // ---- helpers

    private String register(String username, String role, String fullName) throws Exception {
        return body(post(null, "/api/v1/auth/register", Map.of("username", username, "password", "password123",
                "role", role, "fullName", fullName)).andExpect(status().isCreated())).get("accessToken").asText();
    }

    private JsonNode body(ResultActions r) throws Exception {
        return json.readTree(r.andReturn().getResponse().getContentAsString());
    }

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.get(url), token));
    }

    private ResultActions post(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.post(url), token).contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsBytes(body)));
    }

    private ResultActions put(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.put(url), token).contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsBytes(body)));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }
}
