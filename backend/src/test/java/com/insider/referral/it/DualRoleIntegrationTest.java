package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.file.StorageService;

import jakarta.servlet.http.Cookie;

/** One account can look for a job and refer: switch roles, keep the role across refresh, no self-referral. */
@SpringBootTest(properties = {"app.accounts.auto-approve=true",
        "app.admin.username=admin_dual.test",
        "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H",
        "app.jobs.interview-confirm-delay=PT1H"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class DualRoleIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;

    @Test
    void oneAccountCanBeCandidateAndReferrer() throws Exception {
        when(storage.presignedGetUrl(anyString(), any())).thenReturn("https://files.local/signed");
        String admin = token(post(null, "/api/v1/auth/login", Map.of("username", "admin_dual.test", "password", "admin-pass-123")));

        // signs up looking for a job
        String cand = token(post(null, "/api/v1/auth/register", Map.of("username", "dual_dual.test", "password", "password123",
                "role", "CANDIDATE", "fullName", "Dual Person", "linkedinUrl", "linkedin.com/in/dual-person")));
        get(cand, "/api/v1/me").andExpect(jsonPath("$.role").value("CANDIDATE")).andExpect(jsonPath("$.roles.length()").value(1));
        get(cand, "/api/v1/referrer/profile").andExpect(status().isForbidden());

        // starts referring too: the referrer profile is created with the same name
        MockHttpServletResponse switched = post(cand, "/api/v1/auth/switch-role", Map.of("role", "REFERRER"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.user.role").value("REFERRER"))
                .andExpect(jsonPath("$.user.roles[0]").value("CANDIDATE"))
                .andExpect(jsonPath("$.user.roles[1]").value("REFERRER"))
                .andReturn().getResponse();
        String ref = json.readTree(switched.getContentAsString()).get("accessToken").asText();
        get(ref, "/api/v1/referrer/profile").andExpect(status().isOk()).andExpect(jsonPath("$.fullName").value("Dual Person"));

        // verified by the admin, then posts an opportunity
        post(ref, "/api/v1/referrer/verification", Map.of("companyName", "Initech", "roleTitle", "Engineer")).andExpect(status().isCreated());
        for (JsonNode v : body(get(admin, "/api/v1/admin/verifications"))) {
            if (v.get("username").asText().equals("dual_dual.test")) {
                post(admin, "/api/v1/admin/verifications/" + v.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());
            }
        }
        put(ref, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "payoutMode", "PLATFORM", "nickname", nick()))
                .andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));
        long opp = body(post(ref, "/api/v1/opportunities", Map.of("title", "Backend Engineer", "roleCategory", "SOFTWARE",
                "jobLink", "https://initech.test/jobs/1", "price", 250, "capacity", 3))).get("id").asLong();
        long offer = body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0).get("offerId").asLong();

        // back to looking for a job: can't request a referral from yourself
        MockHttpServletResponse back = post(ref, "/api/v1/auth/switch-role", Map.of("role", "CANDIDATE"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.user.role").value("CANDIDATE")).andReturn().getResponse();
        String cand2 = json.readTree(back.getContentAsString()).get("accessToken").asText();
        post(cand2, "/api/v1/candidate/cvs", Map.of("label", "Backend", "url", "https://drive.google.com/file/d/test-cv/view")).andExpect(status().isCreated());
        post(cand2, "/api/v1/requests", Map.of("offerId", offer))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("OWN_OFFER"));

        // the session keeps its role across a refresh, and the next login starts in the role used last
        String cookie = refreshCookie(back);
        mvc.perform(MockMvcRequestBuilders.post("/api/v1/auth/refresh").cookie(new Cookie("ir_refresh", cookie)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.user.role").value("CANDIDATE"));
        post(null, "/api/v1/auth/login", Map.of("username", "dual_dual.test", "password", "password123"))
                .andExpect(jsonPath("$.user.role").value("CANDIDATE"));

        // admin sees the account under both roles
        assertThat(get(admin, "/api/v1/admin/users?role=REFERRER&q=dual_dual.test").andReturn().getResponse().getContentAsString())
                .contains("\"username\":\"dual_dual.test\"");
        assertThat(get(admin, "/api/v1/admin/users?role=CANDIDATE&q=dual_dual.test").andReturn().getResponse().getContentAsString())
                .contains("\"username\":\"dual_dual.test\"");

        // admins don't switch
        post(admin, "/api/v1/auth/switch-role", Map.of("role", "CANDIDATE")).andExpect(status().isForbidden());
    }

    // ------------------------------------------------------------------ helpers

    /** Signed up as both: refers and asks for referrals with one login, never switching. */
    @Test
    void bothRolesFromOneLoginWithoutSwitching() throws Exception {
        when(storage.presignedGetUrl(anyString(), any())).thenReturn("https://files.local/signed");
        String admin = token(post(null, "/api/v1/auth/login", Map.of("username", "admin_dual.test", "password", "admin-pass-123")));

        // "both" at sign-up: one token holds both roles
        Map<String, Object> signup = new java.util.HashMap<>(Map.of("username", "both_dual.test", "password", "password123",
                "role", "CANDIDATE", "fullName", "Both Ways", "linkedinUrl", "linkedin.com/in/both-ways"));
        signup.put("bothRoles", true);
        String me = token(post(null, "/api/v1/auth/register", signup));
        get(me, "/api/v1/me").andExpect(jsonPath("$.roles.length()").value(2));
        get(me, "/api/v1/candidate/profile").andExpect(status().isOk());
        get(me, "/api/v1/referrer/profile").andExpect(status().isOk());

        // as an employee: verify and post, with the same token
        verify(admin, me, "both@dual.test", "Hooli");
        long myOpp = body(post(me, "/api/v1/opportunities", Map.of("title", "Data Engineer", "roleCategory", "DATA",
                "jobLink", "https://hooli.test/jobs/1", "capacity", 3))).get("id").asLong();
        long myOffer = body(get(null, "/api/v1/opportunities/" + myOpp + "/offers")).get(0).get("offerId").asLong();

        // someone else's opportunity elsewhere
        String other = token(post(null, "/api/v1/auth/register", Map.of("username", "other_dual.test", "password", "password123",
                "role", "REFERRER", "fullName", "Other Ref", "linkedinUrl", "linkedin.com/in/other-ref")));
        verify(admin, other, "other@dual.test", "Pied Piper");
        long theirOpp = body(post(other, "/api/v1/opportunities", Map.of("title", "Backend Engineer", "roleCategory", "BACKEND",
                "jobLink", "https://piedpiper.test/jobs/1", "capacity", 3))).get("id").asLong();
        long theirOffer = body(get(null, "/api/v1/opportunities/" + theirOpp + "/offers")).get(0).get("offerId").asLong();

        // as a job seeker: request a referral, still the same token
        post(me, "/api/v1/candidate/cvs", Map.of("label", "Backend", "url", "https://drive.google.com/file/d/test-cv/view")).andExpect(status().isCreated());
        long mine = body(post(me, "/api/v1/requests", Map.of("offerId", theirOffer)).andExpect(status().isCreated())).get("id").asLong();

        // a candidate asks me for a referral; I open and accept it, same token
        String cand = token(post(null, "/api/v1/auth/register", Map.of("username", "seeker_dual.test", "password", "password123",
                "role", "CANDIDATE", "fullName", "Seeker", "linkedinUrl", "linkedin.com/in/seeker-dual")));
        post(cand, "/api/v1/candidate/cvs", Map.of("label", "Backend", "url", "https://drive.google.com/file/d/test-cv/view")).andExpect(status().isCreated());
        long incoming = body(post(cand, "/api/v1/requests", Map.of("offerId", myOffer))).get("id").asLong();
        post(me, "/api/v1/requests/" + incoming + "/open", Map.of()).andExpect(jsonPath("$.viewerSide").value("REFERRER"));
        post(me, "/api/v1/requests/" + incoming + "/accept", Map.of()).andExpect(jsonPath("$.status").value("ACCEPTED"));
        post(me, "/api/v1/requests/" + incoming + "/chat", Map.of("body", "Welcome!")).andExpect(jsonPath("$.senderRole").value("REFERRER"));

        // each request knows which side I'm on; each list shows one side
        get(me, "/api/v1/requests/" + mine).andExpect(jsonPath("$.viewerSide").value("CANDIDATE"));
        get(me, "/api/v1/requests/" + incoming).andExpect(jsonPath("$.viewerSide").value("REFERRER"));
        assertThat(body(get(me, "/api/v1/requests?as=CANDIDATE")).get(0).get("id").asLong()).isEqualTo(mine);
        assertThat(body(get(me, "/api/v1/requests?as=REFERRER")).get(0).get("id").asLong()).isEqualTo(incoming);

        // the other referrer opens my request and writes; my inbox has both conversations, each with its side
        post(other, "/api/v1/requests/" + mine + "/open", Map.of()).andExpect(status().isOk());
        post(other, "/api/v1/requests/" + mine + "/chat", Map.of("body", "Apply on the site first")).andExpect(status().isCreated());
        JsonNode inbox = body(get(me, "/api/v1/chats"));
        assertThat(inbox).hasSize(2);
        java.util.Set<String> sides = new java.util.HashSet<>();
        inbox.forEach(c -> sides.add(c.get("side").asText()));
        assertThat(sides).containsExactlyInAnyOrder("CANDIDATE", "REFERRER");
        get(me, "/api/v1/chats/unread-count").andExpect(jsonPath("$.count").value(1));

        // a single-role user still can't use the other side
        get(cand, "/api/v1/requests?as=REFERRER").andExpect(status().isForbidden());
        get(cand, "/api/v1/referrer/profile").andExpect(status().isForbidden());
        // and nobody can request a referral from themselves
        post(me, "/api/v1/requests", Map.of("offerId", myOffer)).andExpect(jsonPath("$.code").value("OWN_OFFER"));
    }

    private void verify(String admin, String token, String email, String company) throws Exception {
        post(token, "/api/v1/referrer/verification", Map.of("companyName", company, "roleTitle", "Engineer")).andExpect(status().isCreated());
        for (JsonNode v : body(get(admin, "/api/v1/admin/verifications"))) {
            if (v.get("username").asText().equals(email.replace("@", "_"))) {
                post(admin, "/api/v1/admin/verifications/" + v.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());
            }
        }
        put(token, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "payoutMode", "PLATFORM", "nickname", nick()))
                .andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));
    }

    private static String refreshCookie(MockHttpServletResponse res) {
        String h = res.getHeader("Set-Cookie");
        return h.substring("ir_refresh=".length(), h.indexOf(';'));
    }

    private long upload(String token) throws Exception {
        MockMultipartFile file = new MockMultipartFile("file", "cv.pdf", "application/pdf", "%PDF-1.4 test".getBytes(StandardCharsets.US_ASCII));
        return body(mvc.perform(multipart("/api/v1/files").file(file).param("purpose", "CV")
                .header("Authorization", "Bearer " + token)).andExpect(status().isCreated())).get("id").asLong();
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
