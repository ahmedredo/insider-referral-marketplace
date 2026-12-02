package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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
import com.insider.referral.user.GoogleTokenVerifier;
import com.insider.referral.user.GoogleTokenVerifier.GoogleIdentity;

/**
 * Sign-up has two independent steps, each with its own status:
 * 1. email: sign up with Google (confirmed at once) or an email + password (confirmed from the emailed link);
 * 2. LinkedIn: add the profile after sign-up and verify it with a code our team checks.
 * Either can be done first; finishing (or failing) one never changes the other.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.admin.email=admin@twostep.test",
        "app.admin.password=admin-pass-123", "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import({TestDatabase.class, TestMailbox.class})
class TwoStepSignupIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;
    @MockBean GoogleTokenVerifier google;

    @Test
    void googleSignUpNeedsNoLinkedinAndLinkedinIsVerifiedLater() throws Exception {
        when(google.verify("tok-2s")).thenReturn(new GoogleIdentity("sub-2s", "mona.twostep@gmail.com", "Mona"));
        google(Map.of("idToken", "tok-2s")).andExpect(jsonPath("$.code").value("GOOGLE_SIGNUP_REQUIRED"));

        // step 1 only: Gmail, no LinkedIn
        JsonNode t = body(google(Map.of("idToken", "tok-2s", "role", "CANDIDATE", "fullName", "Mona Twostep")).andExpect(status().isOk()));
        String mona = t.get("accessToken").asText();
        assertThat(t.at("/user/emailVerified").asBoolean()).isTrue();
        assertThat(t.at("/user/googleLinked").asBoolean()).isTrue();
        assertThat(t.at("/user/linkedinStatus").asText()).isEqualTo("NOT_ADDED");

        // step 2: add LinkedIn, get a code, our team confirms it
        get(mona, "/api/v1/me/linkedin").andExpect(jsonPath("$.status").value("NOT_ADDED"));
        post(mona, "/api/v1/me/linkedin/verification", Map.of()).andExpect(jsonPath("$.code").value("LINKEDIN_REQUIRED"));
        put(mona, "/api/v1/me/linkedin", Map.of("linkedinUrl", "https://www.linkedin.com/in/mona-twostep/"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.status").value("UNVERIFIED"))
                .andExpect(jsonPath("$.linkedinUrl").value("https://www.linkedin.com/in/mona-twostep"));
        JsonNode started = body(post(mona, "/api/v1/me/linkedin/verification", Map.of()).andExpect(status().isOk()));
        assertThat(started.get("status").asText()).isEqualTo("PENDING");
        assertThat(started.at("/check/otp").asText()).hasSize(6);
        assertThat(started.at("/check/companyName").isMissingNode()).isTrue();       // LinkedIn only: no company

        String admin = adminToken();
        JsonNode queued = find(body(get(admin, "/api/v1/admin/verifications")), "mona.twostep@gmail.com");
        assertThat(queued.get("fullName").asText()).isEqualTo("Mona Twostep");
        post(admin, "/api/v1/admin/verifications/" + queued.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());

        JsonNode me = body(get(mona, "/api/v1/me"));
        assertThat(me.get("linkedinStatus").asText()).isEqualTo("VERIFIED");
        assertThat(me.get("emailVerified").asBoolean()).isTrue();                    // untouched
        assertThat(body(get(mona, "/api/v1/notifications")).toString()).contains("LINKEDIN_VERIFIED");

        // a verified profile is locked
        put(mona, "/api/v1/me/linkedin", Map.of("linkedinUrl", "linkedin.com/in/someone-else"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("LINKEDIN_LOCKED"));
        post(mona, "/api/v1/me/linkedin/verification", Map.of()).andExpect(jsonPath("$.code").value("LINKEDIN_ALREADY_VERIFIED"));
    }

    @Test
    void emailAndLinkedinDoNotWaitForEachOther() throws Exception {
        // email + password, no LinkedIn: the email is not confirmed yet
        JsonNode t = body(post(null, "/api/v1/auth/register", Map.of("email", "omar.twostep@mail.test", "password", "password123",
                "role", "CANDIDATE", "fullName", "Omar Twostep")).andExpect(status().isCreated()));
        String omar = t.get("accessToken").asText();
        assertThat(t.at("/user/emailVerified").asBoolean()).isFalse();
        assertThat(t.at("/user/linkedinStatus").asText()).isEqualTo("NOT_ADDED");

        // LinkedIn first, while the email is still unconfirmed
        put(omar, "/api/v1/me/linkedin", Map.of("linkedinUrl", "linkedin.com/in/omar-twostep")).andExpect(status().isOk());
        post(omar, "/api/v1/me/linkedin/verification", Map.of()).andExpect(jsonPath("$.status").value("PENDING"));
        String admin = adminToken();
        long id = find(body(get(admin, "/api/v1/admin/verifications")), "omar.twostep@mail.test").get("id").asLong();
        post(admin, "/api/v1/admin/verifications/" + id + "/reject", Map.of("reason", "The code came from another profile"))
                .andExpect(status().isOk());
        JsonNode me = body(get(omar, "/api/v1/me"));
        assertThat(me.get("linkedinStatus").asText()).isEqualTo("REJECTED");
        assertThat(me.get("emailVerified").asBoolean()).isFalse();
        assertThat(body(get(omar, "/api/v1/me/linkedin")).at("/check/reason").asText()).contains("another profile");

        // the email step still works on its own, and leaves LinkedIn as it was
        post(null, "/api/v1/auth/email/verify", Map.of("token", TestMailbox.token("omar.twostep@mail.test", "Confirm your email")))
                .andExpect(status().isNoContent());
        me = body(get(omar, "/api/v1/me"));
        assertThat(me.get("emailVerified").asBoolean()).isTrue();
        assertThat(me.get("linkedinStatus").asText()).isEqualTo("REJECTED");

        // fix the link and try again
        put(omar, "/api/v1/me/linkedin", Map.of("linkedinUrl", "linkedin.com/in/omar-twostep-real"))
                .andExpect(jsonPath("$.status").value("UNVERIFIED"));
        post(omar, "/api/v1/me/linkedin/verification", Map.of()).andExpect(jsonPath("$.status").value("PENDING"));

        // the same LinkedIn can't be used by two accounts
        String other = body(post(null, "/api/v1/auth/register", Map.of("email", "other.twostep@mail.test", "password", "password123",
                "role", "CANDIDATE", "fullName", "Other"))).get("accessToken").asText();
        put(other, "/api/v1/me/linkedin", Map.of("linkedinUrl", "linkedin.com/in/omar-twostep-real"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("LINKEDIN_TAKEN"));
        put(other, "/api/v1/me/linkedin", Map.of("linkedinUrl", "not a link"))
                .andExpect(jsonPath("$.code").value("INVALID_LINKEDIN_URL"));
    }

    @Test
    void referrerWorkCheckAlsoVerifiesLinkedin() throws Exception {
        String sara = body(post(null, "/api/v1/auth/register", Map.of("email", "sara.twostep@mail.test", "password", "password123",
                "role", "REFERRER", "fullName", "Sara Twostep")).andExpect(status().isCreated())).get("accessToken").asText();

        // the work check needs a LinkedIn profile: given right there when the account has none
        post(sara, "/api/v1/referrer/verification", Map.of("companyName", "Twostep Co", "roleTitle", "Engineer"))
                .andExpect(jsonPath("$.code").value("LINKEDIN_REQUIRED"));
        post(sara, "/api/v1/referrer/verification", Map.of("companyName", "Twostep Co", "roleTitle", "Engineer",
                "linkedinUrl", "linkedin.com/in/sara-twostep")).andExpect(status().isCreated());
        assertThat(body(get(sara, "/api/v1/me")).get("linkedinStatus").asText()).isEqualTo("PENDING");

        // asking for a LinkedIn code shows the work check's code instead of making a second one
        JsonNode li = body(post(sara, "/api/v1/me/linkedin/verification", Map.of()));
        assertThat(li.at("/check/companyName").asText()).isEqualTo("Twostep Co");

        String admin = adminToken();
        long id = find(body(get(admin, "/api/v1/admin/verifications")), "sara.twostep@mail.test").get("id").asLong();
        post(admin, "/api/v1/admin/verifications/" + id + "/approve", Map.of()).andExpect(status().isOk());
        JsonNode me = body(get(sara, "/api/v1/me"));
        assertThat(me.get("linkedinStatus").asText()).isEqualTo("VERIFIED");
        assertThat(me.get("emailVerified").asBoolean()).isFalse();                   // the email step is separate
        get(sara, "/api/v1/referrer/profile").andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));
    }

    // ---- helpers

    private String adminToken() throws Exception {
        return body(post(null, "/api/v1/auth/login", Map.of("email", "admin@twostep.test", "password", "admin-pass-123")))
                .get("accessToken").asText();
    }

    private static JsonNode find(JsonNode list, String email) {
        for (JsonNode n : list) if (email.equals(n.get("email").asText())) return n;
        throw new AssertionError("not in the queue: " + email);
    }

    private ResultActions google(Map<String, Object> body) throws Exception {
        return post(null, "/api/v1/auth/google", new HashMap<>(body));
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
