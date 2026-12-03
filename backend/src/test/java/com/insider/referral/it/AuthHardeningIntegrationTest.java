package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.web.servlet.MockMvc;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.file.StorageService;

import jakarta.servlet.http.Cookie;

/** Refresh token as HttpOnly cookie for browsers, in the body for mobile; DB-backed rate limiting. */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H",
        "app.jwt.access-ttl=PT20M", "app.jwt.refresh-ttl=P7D"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class AuthHardeningIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;
    @Autowired javax.sql.DataSource dataSource;

    private MockHttpServletResponse register(String email, String linkedin, boolean mobile) throws Exception {
        var req = post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsBytes(Map.of("username", email.replace("@", "_"), "password", "password123", "role", "CANDIDATE",
                        "fullName", "X", "linkedinUrl", linkedin)));
        if (mobile) req.header("X-Client", "mobile");
        return mvc.perform(req).andExpect(status().isCreated()).andReturn().getResponse();
    }

    @Test
    void browserGetsHttpOnlyCookieAndNoTokenInBody() throws Exception {
        MockHttpServletResponse res = register("web@hard.test", "linkedin.com/in/hard-web", false);
        assertThat(json.readTree(res.getContentAsString()).has("refreshToken")).isFalse();
        // session lengths come from the settings (app.jwt.*): 20 minutes and 7 days here
        assertThat(json.readTree(res.getContentAsString()).get("expiresIn").asLong()).isEqualTo(20 * 60);
        assertThat(res.getHeader("Set-Cookie")).contains("Max-Age=" + 7 * 24 * 3600);
        String setCookie = res.getHeader("Set-Cookie");
        assertThat(setCookie).contains("ir_refresh=").contains("HttpOnly").contains("SameSite=Strict").contains("Path=/api/v1/auth");
        String token = setCookie.substring("ir_refresh=".length(), setCookie.indexOf(';'));

        // refresh with the cookie only; the token rotates
        MockHttpServletResponse refreshed = mvc.perform(post("/api/v1/auth/refresh").cookie(new Cookie("ir_refresh", token)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.accessToken").isNotEmpty()).andReturn().getResponse();
        assertThat(refreshed.getHeader("Set-Cookie")).doesNotContain(token);

        String newer = refreshed.getHeader("Set-Cookie").substring("ir_refresh=".length(), refreshed.getHeader("Set-Cookie").indexOf(';'));

        // the same browser refreshing twice at once (two tabs, a reload): the just-rotated cookie still works
        mvc.perform(post("/api/v1/auth/refresh").cookie(new Cookie("ir_refresh", token))).andExpect(status().isOk());

        // reusing it later is treated as theft: every session of that user ends, the newer one too
        try (var c = dataSource.getConnection();
             var st = c.prepareStatement("update refresh_tokens set rotated_at = now() - interval '5 minutes' where rotated_at is not null"
                     + " and user_id = (select id from users where username = 'web_hard.test')")) {
            st.executeUpdate();
        }
        mvc.perform(post("/api/v1/auth/refresh").cookie(new Cookie("ir_refresh", token))).andExpect(status().isUnauthorized());
        mvc.perform(post("/api/v1/auth/refresh").cookie(new Cookie("ir_refresh", newer))).andExpect(status().isUnauthorized());
        // no cookie, no body -> 401, not 500
        mvc.perform(post("/api/v1/auth/refresh")).andExpect(status().isUnauthorized());
        // logout without an access token clears the cookie
        assertThat(mvc.perform(post("/api/v1/auth/logout")).andExpect(status().isNoContent()).andReturn().getResponse()
                .getHeader("Set-Cookie")).contains("Max-Age=0");
    }

    @Test
    void mobileGetsRefreshTokenInBody() throws Exception {
        MockHttpServletResponse res = register("app@hard.test", "linkedin.com/in/hard-app", true);
        String token = json.readTree(res.getContentAsString()).get("refreshToken").asText();
        mvc.perform(post("/api/v1/auth/refresh").header("X-Client", "mobile").contentType(MediaType.APPLICATION_JSON)
                        .content(json.writeValueAsBytes(Map.of("refreshToken", token))))
                .andExpect(status().isOk()).andExpect(jsonPath("$.refreshToken").isNotEmpty());
    }

    @Test
    void failedLoginsAreCountedEvenThoughTheLoginRollsBack() throws Exception {
        register("brute@hard.test", "linkedin.com/in/hard-brute", false);
        byte[] wrong = json.writeValueAsBytes(Map.of("username", "brute_hard.test", "password", "wrong-password"));
        for (int i = 0; i < 10; i++) {
            mvc.perform(post("/api/v1/auth/login").contentType(MediaType.APPLICATION_JSON).content(wrong)).andExpect(status().isUnauthorized());
        }
        mvc.perform(post("/api/v1/auth/login").contentType(MediaType.APPLICATION_JSON).content(wrong))
                .andExpect(status().isTooManyRequests()).andExpect(jsonPath("$.code").value("RATE_LIMITED"));
    }
}
