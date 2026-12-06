package com.insider.referral.it;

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
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.file.StorageService;
import com.insider.referral.user.AppleTokenVerifier;
import com.insider.referral.user.GoogleTokenVerifier;
import com.insider.referral.user.GoogleTokenVerifier.GoogleIdentity;

/**
 * With ADMIN_ENTRY_KEY set, admins sign in only on the private admin page (its address holds the key): the public
 * sign-in answers them like unknown accounts, the admin page lets nobody else in, and a wrong key is a plain 404.
 */
@SpringBootTest(properties = {"app.admin.username=door_admin", "app.admin.password=door-pass-123",
        "app.admin.emails=chief@door.test", "app.admin.entry-key=back-door-7421",
        "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class AdminEntranceIntegrationTest {
    static final String KEY = "back-door-7421";

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;
    @MockBean GoogleTokenVerifier google;
    @MockBean AppleTokenVerifier apple;

    @Test
    void theEntranceOnlyOpensWithItsKey() throws Exception {
        post("/api/v1/auth/admin/entry", Map.of("key", KEY)).andExpect(status().isNoContent());
        post("/api/v1/auth/admin/entry", Map.of("key", "guess")).andExpect(status().isNotFound());
        post("/api/v1/auth/admin/login", Map.of("key", "guess", "username", "door_admin", "password", "door-pass-123"))
                .andExpect(status().isNotFound());
    }

    @Test
    void adminsSignInOnlyThroughTheirEntrance() throws Exception {
        // the public page answers like for a stranger
        post("/api/v1/auth/login", Map.of("username", "door_admin", "password", "door-pass-123"))
                .andExpect(status().isUnauthorized()).andExpect(jsonPath("$.code").value("BAD_CREDENTIALS"));
        googleAs("g-chief", "chief@door.test");
        post("/api/v1/auth/google", Map.of("idToken", "tok-g-chief"))
                .andExpect(status().isUnauthorized()).andExpect(jsonPath("$.code").value("BAD_CREDENTIALS"));

        // the private page lets them in
        post("/api/v1/auth/admin/login", Map.of("key", KEY, "username", "door_admin", "password", "door-pass-123"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.user.role").value("ADMIN"));
        post("/api/v1/auth/admin/google", Map.of("key", KEY, "idToken", "tok-g-chief"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.user.role").value("ADMIN"));
    }

    @Test
    void nobodyElseGetsInThroughTheAdminEntrance() throws Exception {
        post("/api/v1/auth/register", Map.of("username", "plain_seeker", "password", "password123", "role", "CANDIDATE",
                "fullName", "Plain Seeker")).andExpect(status().isCreated());
        post("/api/v1/auth/admin/login", Map.of("key", KEY, "username", "plain_seeker", "password", "password123"))
                .andExpect(status().isUnauthorized());
        // a new Google account doesn't get a sign-up there either
        googleAs("g-new", "new@person.test");
        post("/api/v1/auth/admin/google", Map.of("key", KEY, "idToken", "tok-g-new")).andExpect(status().isUnauthorized());
        // and people sign in on the public page as before
        post("/api/v1/auth/login", Map.of("username", "plain_seeker", "password", "password123")).andExpect(status().isOk());
    }

    private void googleAs(String sub, String email) {
        when(google.verify("tok-" + sub)).thenReturn(new GoogleIdentity(sub, email, "Some One"));
    }

    private ResultActions post(String url, Object body) throws Exception {
        return mvc.perform(MockMvcRequestBuilders.post(url).header("X-Client", "mobile")
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }
}
