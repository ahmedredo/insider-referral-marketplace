package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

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
 * People sign in with Google (the address is confirmed by Google). Only admins have passwords: the emergency admin
 * (seeded, username + password, no email) and Google admins who set one, who can also get a reset link at their
 * Google address. Job seekers and referrers can't set a password or get a reset link. Links work once and expire.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.admin.username=admin_mail.test", "app.admin.password=admin-pass-123",
        "app.admin.emails=forgot@mail.test",
        "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import({TestDatabase.class, TestMailbox.class})
class AccountEmailIntegrationTest {
    private static final String CONFIRM = "Confirm your email", RESET = "Reset your password", CHANGED = "Your password was changed";

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired javax.sql.DataSource dataSource;
    @MockBean StorageService storage;
    @MockBean GoogleTokenVerifier google;

    @Test
    void usernameAccountsHaveNoEmailAndGoogleOnesAreConfirmed() throws Exception {
        String plain = register("no_mail_user", "no-mail").get("accessToken").asText();
        get(plain, "/api/v1/me").andExpect(jsonPath("$.email").doesNotExist()).andExpect(jsonPath("$.emailVerified").value(false))
                .andExpect(jsonPath("$.hasPassword").value(true));
        post(plain, "/api/v1/me/email/verification", Map.of()).andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("NO_EMAIL"));

        String g = googleSignUp("g-confirm", "confirm@mail.test", "confirm-me").get("accessToken").asText();
        get(g, "/api/v1/me").andExpect(jsonPath("$.emailVerified").value(true)).andExpect(jsonPath("$.hasPassword").value(false));
        assertThat(TestMailbox.last("confirm@mail.test", CONFIRM)).isEmpty();
    }

    @Test
    void confirmLinkStillWorksForAnUnconfirmedAddress() throws Exception {
        String token = googleSignUp("g-relink", "relink@mail.test", "relink-me").get("accessToken").asText();
        try (var c = dataSource.getConnection(); var st = c.prepareStatement(
                "update users set email_verified = false where email = 'relink@mail.test'")) {
            st.executeUpdate();
        }
        post(token, "/api/v1/me/email/verification", Map.of()).andExpect(status().isNoContent());
        String link = TestMailbox.token("relink@mail.test", CONFIRM);
        assertThat(TestMailbox.last("relink@mail.test", CONFIRM).orElseThrow().text()).contains("/verify-email?token=");
        post(null, "/api/v1/auth/email/verify", Map.of("token", "nope")).andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("INVALID_TOKEN"));
        post(null, "/api/v1/auth/email/verify", Map.of("token", link)).andExpect(status().isNoContent());
        get(token, "/api/v1/me").andExpect(jsonPath("$.emailVerified").value(true));
        post(null, "/api/v1/auth/email/verify", Map.of("token", link)).andExpect(status().isBadRequest());

        // the admin sees it in the user list
        String admin = body(login("admin_mail.test", "admin-pass-123")).get("accessToken").asText();
        assertThat(body(get(admin, "/api/v1/admin/users?q=relink")).get("content").get(0).get("emailVerified").asBoolean()).isTrue();
    }

    @Test
    void nonAdminsCantSetAPasswordOrGetAResetLink() throws Exception {
        String g = googleSignUp("g-nopass", "nopass@mail.test", "no-pass").get("accessToken").asText();
        post(g, "/api/v1/me/password", Map.of("newPassword", "password123")).andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("PASSWORD_ADMIN_ONLY"));
        String plain = register("plain_nopass", "plain-no-pass").get("accessToken").asText();
        post(plain, "/api/v1/me/password", Map.of("currentPassword", "password123", "newPassword", "changed-pass-1"))
                .andExpect(status().isForbidden()).andExpect(jsonPath("$.code").value("PASSWORD_ADMIN_ONLY"));
        // asking for a reset link gets the usual answer, but nothing is sent
        int before = TestMailbox.SENT.size();
        post(null, "/api/v1/auth/password/forgot", Map.of("email", "nopass@mail.test")).andExpect(status().isNoContent());
        assertThat(TestMailbox.SENT).hasSize(before);
    }

    @Test
    void googleAdminSetsAPasswordThenResetsIt() throws Exception {
        // forgot@mail.test is in ADMIN_EMAILS: its Google sign-in makes an admin
        when(google.verify("tok-g-forgot")).thenReturn(new GoogleIdentity("g-forgot", "forgot@mail.test", "Admin Tester"));
        JsonNode reg = body(mvc.perform(MockMvcRequestBuilders.post("/api/v1/auth/google").header("X-Client", "mobile")
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(Map.of("idToken", "tok-g-forgot"))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.user.role").value("ADMIN")));
        String access = reg.get("accessToken").asText();
        String username = reg.get("user").get("username").asText();
        assertThat(username).isEqualTo("forgot");
        // no password yet: set one without the current one, then the username signs in too
        post(access, "/api/v1/me/password", Map.of("newPassword", "password123")).andExpect(status().isNoContent());
        login(username, "password123").andExpect(status().isOk());
        String oldRefresh = reg.get("refreshToken").asText();

        // the same answer for an unknown email, and nothing is sent
        int before = TestMailbox.SENT.size();
        post(null, "/api/v1/auth/password/forgot", Map.of("email", "nobody@mail.test")).andExpect(status().isNoContent());
        assertThat(TestMailbox.SENT).hasSize(before);

        post(null, "/api/v1/auth/password/forgot", Map.of("email", " FORGOT@mail.test ")).andExpect(status().isNoContent());
        String first = TestMailbox.token("forgot@mail.test", RESET);
        post(null, "/api/v1/auth/password/forgot", Map.of("email", "forgot@mail.test")).andExpect(status().isNoContent());
        String link = TestMailbox.token("forgot@mail.test", RESET);
        assertThat(TestMailbox.last("forgot@mail.test", RESET).orElseThrow().text()).contains("/reset-password?token=");

        post(null, "/api/v1/auth/password/reset", Map.of("token", first, "newPassword", "brand-new-pass"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_TOKEN"));    // replaced by the newer link
        post(null, "/api/v1/auth/password/reset", Map.of("token", link, "newPassword", "short")).andExpect(status().isBadRequest());
        post(null, "/api/v1/auth/password/reset", Map.of("token", link, "newPassword", "brand-new-pass")).andExpect(status().isNoContent());
        post(null, "/api/v1/auth/password/reset", Map.of("token", link, "newPassword", "another-pass-1")).andExpect(status().isBadRequest());

        // old password out, new one in; every old session ended; the owner is told
        login(username, "password123").andExpect(status().isUnauthorized());
        login(username, "brand-new-pass").andExpect(status().isOk());
        mvc.perform(MockMvcRequestBuilders.post("/api/v1/auth/refresh").header("X-Client", "mobile")
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(Map.of("refreshToken", oldRefresh))))
                .andExpect(status().isUnauthorized());
        assertThat(TestMailbox.last("forgot@mail.test", CHANGED)).isPresent();

        // a link older than an hour doesn't work
        post(null, "/api/v1/auth/password/forgot", Map.of("email", "forgot@mail.test")).andExpect(status().isNoContent());
        String late = TestMailbox.token("forgot@mail.test", RESET);
        try (var c = dataSource.getConnection(); var st = c.prepareStatement(
                "update account_tokens set expires_at = now() - interval '1 minute' where used_at is null and purpose = 'RESET_PASSWORD'")) {
            st.executeUpdate();
        }
        post(null, "/api/v1/auth/password/reset", Map.of("token", late, "newPassword", "late-pass-123")).andExpect(status().isBadRequest());

        // and asking too often is limited (3 an hour per email)
        post(null, "/api/v1/auth/password/forgot", Map.of("email", "forgot@mail.test")).andExpect(status().isTooManyRequests());
    }

    @Test
    void emergencyAdminSignsInAndChangesItsPassword() throws Exception {
        String token = body(login("admin_mail.test", "admin-pass-123").andExpect(status().isOk())
                .andExpect(jsonPath("$.user.role").value("ADMIN"))).get("accessToken").asText();
        post(token, "/api/v1/me/password", Map.of("currentPassword", "wrong-one", "newPassword", "changed-pass-1"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("WRONG_PASSWORD"));
        post(token, "/api/v1/me/password", Map.of("currentPassword", "admin-pass-123", "newPassword", "changed-pass-1"))
                .andExpect(status().isNoContent());
        login("admin_mail.test", "changed-pass-1").andExpect(status().isOk());
        login("admin_mail.test", "admin-pass-123").andExpect(status().isUnauthorized());
        post(null, "/api/v1/me/password", Map.of("newPassword", "x-pass-1234")).andExpect(status().isUnauthorized());
        // back to the first one for the other tests
        post(token, "/api/v1/me/password", Map.of("currentPassword", "changed-pass-1", "newPassword", "admin-pass-123"))
                .andExpect(status().isNoContent());
    }

    // ------------------------------------------------------------------ helpers

    private JsonNode register(String username, String linkedin) throws Exception {
        return body(mvc.perform(MockMvcRequestBuilders.post("/api/v1/auth/register").header("X-Client", "mobile")
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(Map.of("username", username, "password", "password123",
                        "role", "CANDIDATE", "fullName", "Mail Tester", "linkedinUrl", "linkedin.com/in/" + linkedin))))
                .andExpect(status().isCreated()));
    }

    private JsonNode googleSignUp(String sub, String email, String linkedin) throws Exception {
        String idToken = "tok-" + sub;
        when(google.verify(idToken)).thenReturn(new GoogleIdentity(sub, email, "Mail Tester"));
        return body(mvc.perform(MockMvcRequestBuilders.post("/api/v1/auth/google").header("X-Client", "mobile")
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(Map.of("idToken", idToken, "role", "CANDIDATE",
                        "fullName", "Mail Tester", "linkedinUrl", "linkedin.com/in/" + linkedin))))
                .andExpect(status().isOk()));
    }

    private ResultActions login(String username, String password) throws Exception {
        return post(null, "/api/v1/auth/login", Map.of("username", username, "password", password));
    }

    private JsonNode body(ResultActions r) throws Exception {
        return json.readTree(r.andReturn().getResponse().getContentAsString());
    }

    private ResultActions post(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.post(url), token).contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.get(url), token));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }
}
