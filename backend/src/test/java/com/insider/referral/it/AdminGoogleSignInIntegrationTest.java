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
import com.insider.referral.user.AppleTokenVerifier;
import com.insider.referral.user.GoogleTokenVerifier;
import com.insider.referral.user.GoogleTokenVerifier.GoogleIdentity;

/**
 * Admins sign in with Google: an email in ADMIN_EMAILS, or one an admin invited, becomes an approved ADMIN on its
 * Google sign-in. Nobody else does, a job seeker / referrer account is never promoted, and the emergency
 * username + password admin keeps working.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=false", "app.admin.username=root_admin", "app.admin.password=root-pass-123",
        "app.admin.emails= Boss@Admin.test , second@admin.test,late@admin.test",
        "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class AdminGoogleSignInIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired javax.sql.DataSource dataSource;
    @MockBean StorageService storage;
    @MockBean GoogleTokenVerifier google;
    @MockBean AppleTokenVerifier apple;

    @Test
    void aListedEmailBecomesAnApprovedAdminWithNoOnboarding() throws Exception {
        JsonNode r = body(google("g-boss", "boss@admin.test").andExpect(status().isOk())
                .andExpect(jsonPath("$.user.role").value("ADMIN"))
                .andExpect(jsonPath("$.user.roles", org.hamcrest.Matchers.contains("ADMIN")))
                .andExpect(jsonPath("$.user.approvalStatus").value("APPROVED"))
                .andExpect(jsonPath("$.user.username").value("boss")));
        get(r.get("accessToken").asText(), "/api/v1/admin/stats").andExpect(status().isOk());
        // the next sign-in is the same admin
        google("g-boss", "boss@admin.test").andExpect(status().isOk())
                .andExpect(jsonPath("$.user.id").value(r.get("user").get("id").asLong()));
    }

    @Test
    void anUnlistedEmailNeverBecomesAnAdmin() throws Exception {
        google("g-nobody", "nobody@admin.test").andExpect(status().isNotFound())
                .andExpect(jsonPath("$.code").value("GOOGLE_SIGNUP_REQUIRED"));
        // asking for ADMIN while signing up is refused
        when(google.verify("tok-g-nobody")).thenReturn(new GoogleIdentity("g-nobody", "nobody@admin.test", "No Body"));
        post(null, "/api/v1/auth/google", Map.of("idToken", "tok-g-nobody", "role", "ADMIN", "fullName", "No Body"))
                .andExpect(status().isForbidden());
        post(null, "/api/v1/auth/register", Map.of("username", "wannabe_admin", "password", "password123", "role", "ADMIN",
                "fullName", "Wannabe")).andExpect(status().isForbidden());
        // a normal sign-up is a job seeker, and its token can't open the admin panel
        String cand = body(post(null, "/api/v1/auth/google", Map.of("idToken", "tok-g-nobody", "role", "CANDIDATE", "fullName", "No Body"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.user.role").value("CANDIDATE"))).get("accessToken").asText();
        get(cand, "/api/v1/admin/stats").andExpect(status().isForbidden());
        post(cand, "/api/v1/admin/admin-invites", Map.of("email", "friend@admin.test")).andExpect(status().isForbidden());
    }

    @Test
    void aJobSeekerAccountIsNotPromotedSilently() throws Exception {
        // a job seeker whose address was later put in ADMIN_EMAILS
        when(google.verify("tok-g-late")).thenReturn(new GoogleIdentity("g-late", "early@user.test", "Late Comer"));
        post(null, "/api/v1/auth/google", Map.of("idToken", "tok-g-late", "role", "CANDIDATE", "fullName", "Late Comer"))
                .andExpect(status().isOk());
        sql("update users set email = 'late@admin.test' where email = 'early@user.test'");
        google("g-late", "late@admin.test").andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("ADMIN_EMAIL_HAS_ACCOUNT"));
        sql("update users set email = 'early@user.test' where email = 'late@admin.test'");
    }

    @Test
    void anAdminEmailCantUseApple() throws Exception {
        when(apple.verify("apple-second")).thenReturn(new AppleTokenVerifier.AppleIdentity("a-second", "second@admin.test", null));
        post(null, "/api/v1/auth/apple", Map.of("idToken", "apple-second", "role", "CANDIDATE", "fullName", "Second"))
                .andExpect(status().isForbidden()).andExpect(jsonPath("$.code").value("ADMIN_USE_GOOGLE"));
    }

    @Test
    void anInvitedEmailBecomesAnAdminOnItsNextGoogleSignIn() throws Exception {
        String root = body(login("root_admin", "root-pass-123").andExpect(status().isOk())).get("accessToken").asText();

        // not invited yet: a normal sign-up is asked for
        google("g-new", "new.admin@team.test").andExpect(status().isNotFound());

        JsonNode invite = body(post(root, "/api/v1/admin/admin-invites", Map.of("email", " New.Admin@Team.test "))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.email").value("new.admin@team.test"))
                .andExpect(jsonPath("$.invitedBy").value("root_admin")));
        post(root, "/api/v1/admin/admin-invites", Map.of("email", "new.admin@team.test")).andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("INVITE_EXISTS"));
        post(root, "/api/v1/admin/admin-invites", Map.of("email", "not-an-email")).andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("INVALID_EMAIL"));
        assertThat(emails(get(root, "/api/v1/admin/admin-invites"))).contains("new.admin@team.test");

        // a job seeker's address can't be invited
        when(google.verify("tok-g-seeker")).thenReturn(new GoogleIdentity("g-seeker", "seeker@team.test", "Seeker"));
        post(null, "/api/v1/auth/google", Map.of("idToken", "tok-g-seeker", "role", "CANDIDATE", "fullName", "Seeker"))
                .andExpect(status().isOk());
        post(root, "/api/v1/admin/admin-invites", Map.of("email", "seeker@team.test")).andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("EMAIL_HAS_ACCOUNT"));

        // the invited person signs in with Google: an admin, and the invite is used up (who added whom is kept)
        JsonNode admin = body(google("g-new", "new.admin@team.test").andExpect(status().isOk())
                .andExpect(jsonPath("$.user.role").value("ADMIN")));
        assertThat(emails(get(root, "/api/v1/admin/admin-invites"))).doesNotContain("new.admin@team.test");
        assertThat(query("select invited_by || ':' || accepted_user_id from admin_invites where id = " + invite.get("id").asLong()))
                .isEqualTo(rootId() + ":" + admin.get("user").get("id").asLong());
        post(root, "/api/v1/admin/admin-invites", Map.of("email", "new.admin@team.test")).andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("ALREADY_ADMIN"));

        // the new admin can add the next one, and remove a pending invite
        String next = admin.get("accessToken").asText();
        long removeMe = body(post(next, "/api/v1/admin/admin-invites", Map.of("email", "maybe@team.test"))
                .andExpect(status().isCreated())).get("id").asLong();
        mvc.perform(auth(MockMvcRequestBuilders.delete("/api/v1/admin/admin-invites/" + removeMe), next)).andExpect(status().isNoContent());
        assertThat(emails(get(root, "/api/v1/admin/admin-invites"))).doesNotContain("maybe@team.test");
        google("g-maybe", "maybe@team.test").andExpect(status().isNotFound());
    }

    @Test
    void theEmergencyAdminStillSignsInWithUsernameAndPassword() throws Exception {
        login("root_admin", "root-pass-123").andExpect(status().isOk()).andExpect(jsonPath("$.user.role").value("ADMIN"));
        login("root_admin", "wrong-pass-123").andExpect(status().isUnauthorized());
    }

    // ------------------------------------------------------------------ helpers

    private ResultActions google(String sub, String email) throws Exception {
        String idToken = "tok-" + sub;
        when(google.verify(idToken)).thenReturn(new GoogleIdentity(sub, email, "Some One"));
        return post(null, "/api/v1/auth/google", Map.of("idToken", idToken));
    }

    private ResultActions login(String username, String password) throws Exception {
        return post(null, "/api/v1/auth/login", Map.of("username", username, "password", password));
    }

    private java.util.List<String> emails(ResultActions r) throws Exception {
        java.util.List<String> out = new java.util.ArrayList<>();
        body(r.andExpect(status().isOk())).forEach(n -> out.add(n.get("email").asText()));
        return out;
    }

    private long rootId() throws Exception {
        return Long.parseLong(query("select id from users where username = 'root_admin'"));
    }

    private String query(String q) throws Exception {
        try (var c = dataSource.getConnection(); var st = c.createStatement(); var rs = st.executeQuery(q)) {
            rs.next();
            return rs.getString(1);
        }
    }

    private void sql(String q) throws Exception {
        try (var c = dataSource.getConnection(); var st = c.createStatement()) {
            st.executeUpdate(q);
        }
    }

    private JsonNode body(ResultActions r) throws Exception {
        return json.readTree(r.andReturn().getResponse().getContentAsString());
    }

    private ResultActions post(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.post(url), token).header("X-Client", "mobile")
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.get(url), token));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }
}
