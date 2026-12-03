package com.insider.referral.it;

import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.util.HashMap;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.common.ApiException;
import com.insider.referral.file.StorageService;
import com.insider.referral.user.GoogleTokenVerifier;
import com.insider.referral.user.GoogleTokenVerifier.GoogleIdentity;
import com.insider.referral.user.UserRepository;

/** Sign in with Google: sign-up completion (with a username), linking by email, no password login for Google-only accounts. */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class GoogleSignInIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;
    @MockBean GoogleTokenVerifier google;
    @Autowired UserRepository users;

    private ResultActions google(Map<String, Object> body) throws Exception {
        return mvc.perform(post("/api/v1/auth/google").contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    @Test
    void referrerSignsUpWithCompanyAndANicknameInOneStep() throws Exception {
        when(google.verify("tok-ref")).thenReturn(new GoogleIdentity("sub-ref", "mona.ref@gmail.com", "Mona Ref"));
        Map<String, Object> signup = new HashMap<>(Map.of("idToken", "tok-ref", "role", "REFERRER", "fullName", "Mona Ref",
                "linkedinUrl", "linkedin.com/in/mona-ref-google", "companyName", "Globex Google", "roleTitle", "Engineer",
                "anonymous", true));

        // anonymous needs a name to show; nothing is created until it's valid
        google(signup).andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("NICKNAME_REQUIRED"));
        google(Map.of("idToken", "tok-ref")).andExpect(status().isNotFound());

        signup.put("nickname", "Quiet Owl");
        String access = json.readTree(google(signup).andExpect(status().isOk())
                .andExpect(jsonPath("$.user.username").value("mona.ref"))
                .andExpect(jsonPath("$.user.roles", org.hamcrest.Matchers.containsInAnyOrder("CANDIDATE", "REFERRER")))
                .andReturn().getResponse().getContentAsString()).get("accessToken").asText();

        mvc.perform(get("/api/v1/referrer/profile").header("Authorization", "Bearer " + access)).andExpect(status().isOk())
                .andExpect(jsonPath("$.displayMode").value("ANONYMOUS"))
                .andExpect(jsonPath("$.nickname").value("Quiet Owl"))
                .andExpect(jsonPath("$.companyName").value("Globex Google"))
                .andExpect(jsonPath("$.verificationStatus").value("PENDING_VERIFICATION"));
        // the company code is waiting on the next page
        mvc.perform(get("/api/v1/referrer/verification").header("Authorization", "Bearer " + access)).andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("PENDING")).andExpect(jsonPath("$.otp").isNotEmpty());
        // job search is included, without switching
        mvc.perform(get("/api/v1/candidate/profile").header("Authorization", "Bearer " + access)).andExpect(status().isOk());
    }

    @Test
    void newUserFinishesSignUpThenSignsInWithGoogleOnly() throws Exception {
        when(google.verify("tok-new")).thenReturn(new GoogleIdentity("sub-new", "New.User@Gmail.com", "New User"));

        google(Map.of("idToken", "tok-new"))
                .andExpect(status().isNotFound()).andExpect(jsonPath("$.code").value("GOOGLE_SIGNUP_REQUIRED"));

        // name and LinkedIn finish the sign-up; no username or password to pick (made from the Gmail address)
        Map<String, Object> signup = new HashMap<>(Map.of("idToken", "tok-new", "role", "CANDIDATE",
                "linkedinUrl", "linkedin.com/in/google-new"));
        google(signup).andExpect(status().isNotFound()).andExpect(jsonPath("$.code").value("GOOGLE_SIGNUP_REQUIRED"));
        signup.put("fullName", "New User");
        String access = json.readTree(google(signup).andExpect(status().isOk())
                .andExpect(jsonPath("$.user.username").value("new.user"))
                .andReturn().getResponse().getContentAsString()).get("accessToken").asText();
        // no phone number needed to use the app
        mvc.perform(get("/api/v1/candidate/profile").header("Authorization", "Bearer " + access)).andExpect(status().isOk());

        google(Map.of("idToken", "tok-new")).andExpect(status().isOk())
                .andExpect(jsonPath("$.accessToken").isNotEmpty())
                .andExpect(jsonPath("$.user.email").value("new.user@gmail.com"))
                .andExpect(jsonPath("$.user.phone").doesNotExist())
                .andExpect(header().string("Set-Cookie", org.hamcrest.Matchers.containsString("ir_refresh=")));

        // next time the token alone is enough
        google(Map.of("idToken", "tok-new")).andExpect(status().isOk()).andExpect(jsonPath("$.user.role").value("CANDIDATE"));

        // a Google-only account has no password to log in with
        mvc.perform(post("/api/v1/auth/login").contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsBytes(Map.of("username", "new.user", "password", "anything123"))))
                .andExpect(status().isUnauthorized()).andExpect(jsonPath("$.code").value("BAD_CREDENTIALS"));
    }

    @Test
    void usernameAccountsHaveNoEmailSoGoogleDoesNotLinkThem() throws Exception {
        register("solo.user", "linkedin.com/in/google-solo");
        when(google.verify("tok-solo")).thenReturn(new GoogleIdentity("sub-solo", "solo@example.com", "Solo"));

        google(Map.of("idToken", "tok-solo"))
                .andExpect(status().isNotFound()).andExpect(jsonPath("$.code").value("GOOGLE_SIGNUP_REQUIRED"));
        // finishing sign-up with a taken username is refused
        google(Map.of("idToken", "tok-solo", "role", "CANDIDATE", "username", "SOLO.user", "fullName", "Solo",
                "linkedinUrl", "linkedin.com/in/google-solo-2"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("USERNAME_TAKEN"));
    }

    @Test
    void accountThatKeptItsEmailIsLinkedByVerifiedEmail() throws Exception {
        register("linked.user", "linkedin.com/in/google-linked");
        // accounts created before username sign-in keep their email (V12 migration)
        users.findByUsername("linked.user").ifPresent(u -> {
            u.setEmail("linked@example.com");
            users.save(u);
        });
        when(google.verify("tok-link")).thenReturn(new GoogleIdentity("sub-link", "Linked@Example.com", "Linked"));

        google(Map.of("idToken", "tok-link")).andExpect(status().isOk())
                .andExpect(jsonPath("$.user.role").value("REFERRER"))
                .andExpect(jsonPath("$.user.username").value("linked.user"));
        // password login with the username still works
        mvc.perform(post("/api/v1/auth/login").contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsBytes(Map.of("username", "Linked.User", "password", "password123"))))
                .andExpect(status().isOk());
    }

    private void register(String username, String linkedin) throws Exception {
        mvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsBytes(Map.of("username", username, "password", "password123", "role", "REFERRER",
                        "fullName", "Someone", "linkedinUrl", linkedin))))
                .andExpect(status().isCreated());
    }

    @Test
    void badTokenAndConfigEndpoint() throws Exception {
        when(google.verify(anyString())).thenThrow(new ApiException(HttpStatus.UNAUTHORIZED, "GOOGLE_TOKEN_INVALID", "x"));
        google(Map.of("idToken", "forged")).andExpect(status().isUnauthorized()).andExpect(jsonPath("$.code").value("GOOGLE_TOKEN_INVALID"));

        when(google.clientId()).thenReturn("123.apps.googleusercontent.com");
        mvc.perform(get("/api/v1/auth/google/config")).andExpect(status().isOk())
                .andExpect(jsonPath("$.clientId").value("123.apps.googleusercontent.com"));
    }

    @Test
    void signUpCannotCreateAdmins() throws Exception {
        when(google.verify(eq("tok-admin"))).thenReturn(new GoogleIdentity("sub-admin", "boss@example.com", "Boss"));
        google(Map.of("idToken", "tok-admin", "role", "ADMIN", "username", "the.boss", "fullName", "Boss",
                "linkedinUrl", "linkedin.com/in/google-boss")).andExpect(status().isForbidden());
    }
}
