package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.file.StorageService;
import com.insider.referral.user.AppleTokenRevoker;
import com.insider.referral.user.AppleTokenVerifier;
import com.insider.referral.user.AppleTokenVerifier.AppleIdentity;
import com.insider.referral.user.GoogleTokenVerifier;
import com.insider.referral.user.GoogleTokenVerifier.GoogleIdentity;

/** Sign in with Apple (same flow as Google) and deleting one's own account. */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.verification.test-auto-approve=true",
        "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class AppleSignInAndDeletionIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired JdbcTemplate jdbc;
    @MockBean StorageService storage;
    @MockBean AppleTokenVerifier apple;
    @MockBean GoogleTokenVerifier google;
    @MockBean AppleTokenRevoker appleRevoker;

    @Test
    void appleSignUpThenSignInAndLinkingByEmail() throws Exception {
        when(apple.enabled()).thenReturn(true);
        get(null, "/api/v1/auth/apple/config").andExpect(status().isOk())
                .andExpect(jsonPath("$.enabled").value(true)).andExpect(jsonPath("$.simulated").value(false));

        when(apple.verify("apple-tok")).thenReturn(new AppleIdentity("apple-sub-1", "x7k2@privaterelay.appleid.com", null));
        post(null, "/api/v1/auth/apple", Map.of("idToken", "apple-tok"))
                .andExpect(status().isNotFound()).andExpect(jsonPath("$.code").value("APPLE_SIGNUP_REQUIRED"));
        JsonNode t = body(post(null, "/api/v1/auth/apple", Map.of("idToken", "apple-tok", "role", "CANDIDATE", "fullName", "Laila Apple"))
                .andExpect(status().isOk()));
        assertThat(t.at("/user/appleLinked").asBoolean()).isTrue();
        assertThat(t.at("/user/emailVerified").asBoolean()).isTrue();
        assertThat(t.at("/user/username").asText()).isEqualTo("x7k2");
        long id = t.at("/user/id").asLong();

        // next time: signed in, no form
        assertThat(body(post(null, "/api/v1/auth/apple", Map.of("idToken", "apple-tok")).andExpect(status().isOk()))
                .at("/user/id").asLong()).isEqualTo(id);

        // a Google account with the same email gets Apple linked instead of a second account
        when(google.verify("g-tok")).thenReturn(new GoogleIdentity("g-sub-link", "same.person@icloud.com", "Same Person"));
        long googleId = body(post(null, "/api/v1/auth/google", Map.of("idToken", "g-tok", "role", "CANDIDATE", "fullName", "Same Person"))
                .andExpect(status().isOk())).at("/user/id").asLong();
        when(apple.verify("apple-tok-2")).thenReturn(new AppleIdentity("apple-sub-2", "Same.Person@icloud.com", null));
        JsonNode linked = body(post(null, "/api/v1/auth/apple", Map.of("idToken", "apple-tok-2")).andExpect(status().isOk()));
        assertThat(linked.at("/user/id").asLong()).isEqualTo(googleId);
        assertThat(linked.at("/user/appleLinked").asBoolean()).isTrue();
        assertThat(linked.at("/user/googleLinked").asBoolean()).isTrue();
    }

    @Test
    void deletingAnAccountErasesItButNotWhileAReferralIsUnderWay() throws Exception {
        when(storage.presignedGetUrl(anyString(), any())).thenReturn("https://files.local/signed");
        // a verified referrer with an offer
        String referrer = register("REFERRER", "ref_delete.test", "Ref Delete", "linkedin.com/in/ref-delete");
        post(referrer, "/api/v1/referrer/verification", Map.of("companyName", "Delete Co", "roleTitle", "Engineer"))
                .andExpect(status().isCreated());
        // paid through the platform: posting needs no InstaPay details of their own
        put(referrer, "/api/v1/referrer/profile", Map.of("payoutMode", "PLATFORM")).andExpect(status().isOk());
        long opp = body(post(referrer, "/api/v1/opportunities", Map.of("title", "Backend Engineer",
                "jobLink", "https://jobs.delete.test/1", "specialization", "backend-development", "seniority", "SENIOR",
                "location", "Cairo", "capacity", 5)).andExpect(status().isCreated())).get("id").asLong();
        long offerId = json.readTree(get(null, "/api/v1/opportunities/" + opp + "/offers").andReturn().getResponse()
                .getContentAsString()).get(0).get("offerId").asLong();

        // job seeker 1 (Apple) asks; job seeker 2 gets referred
        when(apple.verify("apple-del")).thenReturn(new AppleIdentity("apple-sub-del", "leaving@privaterelay.appleid.com", null));
        Map<String, Object> signup = new HashMap<>(Map.of("idToken", "apple-del", "role", "CANDIDATE", "fullName", "Leaving Person",
                "linkedinUrl", "linkedin.com/in/leaving-person"));
        JsonNode leaving = body(post(null, "/api/v1/auth/apple", signup).andExpect(status().isOk()));
        String leaver = leaving.get("accessToken").asText();
        String leaverRefresh = leaving.get("refreshToken").asText();
        long leaverId = leaving.at("/user/id").asLong();
        long cv = body(post(leaver, "/api/v1/candidate/cvs", Map.of("label", "CV", "url", "https://drive.google.com/file/d/leaving/view"))
                .andExpect(status().isCreated())).get("id").asLong();
        long openRequest = body(post(leaver, "/api/v1/requests", Map.of("offerId", offerId, "cvId", cv)).andExpect(status().isCreated()))
                .get("id").asLong();

        String staying = register("CANDIDATE", "stay_delete.test", "Staying Person", "linkedin.com/in/staying-person");
        long cv2 = body(post(staying, "/api/v1/candidate/cvs", Map.of("label", "CV", "url", "https://drive.google.com/file/d/stay/view")))
                .get("id").asLong();
        long referred = body(post(staying, "/api/v1/requests", Map.of("offerId", offerId, "cvId", cv2))).get("id").asLong();
        post(referrer, "/api/v1/requests/" + referred + "/accept", Map.of()).andExpect(status().isOk());
        post(referrer, "/api/v1/requests/" + referred + "/referred", Map.of()).andExpect(jsonPath("$.status").value("REFERRED"));

        // both sides of a referral under way have to finish it first
        delete(referrer, Map.of()).andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("ACTIVE_REFERRALS"));
        delete(staying, null).andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("ACTIVE_REFERRALS"));

        // the Apple job seeker leaves: their open request closes, and they are erased
        delete(leaver, Map.of("appleAuthorizationCode", "fresh-code")).andExpect(status().isNoContent());
        verify(appleRevoker).revoke("fresh-code");

        get(leaver, "/api/v1/me").andExpect(status().isUnauthorized());
        post(null, "/api/v1/auth/refresh", Map.of("refreshToken", leaverRefresh)).andExpect(status().isUnauthorized());

        JsonNode seen = body(get(referrer, "/api/v1/requests/" + openRequest).andExpect(status().isOk()));
        assertThat(seen.get("status").asText()).isEqualTo("CANCELLED");
        assertThat(seen.at("/candidate/fullName").asText()).isEqualTo("Deleted user");
        assertThat(seen.at("/candidate/cvUrl").isNull() || seen.at("/candidate/cvUrl").isMissingNode()).isTrue();
        assertThat(seen.toString()).doesNotContain("leaving-person").doesNotContain("Leaving Person");

        Map<String, Object> row = jdbc.queryForMap("SELECT * FROM users WHERE id = ?", leaverId);
        assertThat(row.get("status")).isEqualTo("DELETED");
        assertThat(row.get("username")).isEqualTo("deleted-" + leaverId);
        assertThat(row.get("email")).isNull();
        assertThat(row.get("apple_sub")).isNull();
        assertThat(row.get("linkedin_url")).isNull();
        assertThat(row.get("deleted_at")).isNotNull();
        assertThat(jdbc.queryForObject("SELECT count(*) FROM candidate_cvs WHERE user_id = ?", Integer.class, leaverId)).isZero();

        // the same Apple ID can start over (deleting is not a block)
        post(null, "/api/v1/auth/apple", Map.of("idToken", "apple-del"))
                .andExpect(status().isNotFound()).andExpect(jsonPath("$.code").value("APPLE_SIGNUP_REQUIRED"));
        long again = body(post(null, "/api/v1/auth/apple", signup).andExpect(status().isOk())).at("/user/id").asLong();
        assertThat(again).isNotEqualTo(leaverId);
    }

    // ---- helpers

    private String register(String role, String username, String name, String linkedin) throws Exception {
        return body(post(null, "/api/v1/auth/register", Map.of("username", username, "password", "password123",
                "role", role, "fullName", name, "linkedinUrl", linkedin)).andExpect(status().isCreated())).get("accessToken").asText();
    }

    private ResultActions post(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.post(url), token).header("X-Client", "mobile")
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions put(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.put(url), token).header("X-Client", "mobile")
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions delete(String token, Object body) throws Exception {
        var b = auth(MockMvcRequestBuilders.delete("/api/v1/me"), token);
        if (body != null) b = b.contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body));
        return mvc.perform(b);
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
