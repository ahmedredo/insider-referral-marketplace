package com.insider.referral.it;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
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

import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.file.StorageService;

/** Sign-ups are limited per client address (scripted mass sign-ups, mail bombing through the verification email). */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.rate-limit.register-per-ip-per-hour=3"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class SignupRateLimitIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;

    private ResultActions register(String ip, int n) throws Exception {
        return mvc.perform(post("/api/v1/auth/register").with(r -> { r.setRemoteAddr(ip); return r; })
                .contentType(MediaType.APPLICATION_JSON)
                .content(json.writeValueAsBytes(Map.of("email", "rl" + n + "@" + ip.replace('.', '-') + ".test", "password", "password123",
                        "role", "CANDIDATE", "fullName", "Rate Limit", "linkedinUrl", "linkedin.com/in/rl-" + ip.replace('.', '-') + "-" + n))));
    }

    @Test
    void fourthSignupFromOneAddressWaits() throws Exception {
        for (int i = 1; i <= 3; i++) register("203.0.113.7", i).andExpect(status().isCreated());
        register("203.0.113.7", 4).andExpect(status().isTooManyRequests());
        register("203.0.113.8", 1).andExpect(status().isCreated());   // other people are not affected
    }
}
