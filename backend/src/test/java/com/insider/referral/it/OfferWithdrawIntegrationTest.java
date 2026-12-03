package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.util.HashMap;
import java.util.List;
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

/** A post stays while any colleague still refers on it; it's removed when the last one withdraws or is done. */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.admin.username=admin_withdraw.test", "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class OfferWithdrawIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;
    private int seq;

    @Test
    void thePostStaysWhileSomeoneStillRefers() throws Exception {
        String admin = body(post(null, "/api/v1/auth/login", Map.of("username", "admin_withdraw.test", "password", "admin-pass-123"))).get("accessToken").asText();
        String poster = verifiedReferrer(admin, "Withdraw Co");
        String colleague = verifiedReferrer(admin, "Withdraw Co");
        String third = verifiedReferrer(admin, "Withdraw Co");

        // ---- the poster leaves; a colleague still refers: the post stays and passes to the colleague
        long opp = post(poster);
        long colleagueOffer = body(post(colleague, "/api/v1/opportunities/" + opp + "/offers", Map.of("price", 150, "capacity", 2))
                .andExpect(status().isCreated())).get("offerId").asLong();
        long posterOffer = myOffer(poster, opp);
        assertThat(body(get(poster, "/api/v1/referrer/offers")).get(0).get("othersReferring").asInt()).isEqualTo(1);
        String cand = candidate();
        long req = body(post(cand, "/api/v1/requests", Map.of("offerId", posterOffer)).andExpect(status().isCreated())).get("id").asLong();

        JsonNode r = body(delete(poster, "/api/v1/offers/" + posterOffer).andExpect(status().isOk()));
        assertThat(r.get("postRemoved").asBoolean()).isFalse();
        assertThat(r.get("othersReferring").asInt()).isEqualTo(1);
        assertThat(r.get("handedOver").asBoolean()).isTrue();
        get(null, "/api/v1/opportunities/" + opp).andExpect(status().isOk());                         // still there
        assertThat(offerIds(opp)).containsExactly(colleagueOffer);
        get(cand, "/api/v1/requests/" + req).andExpect(jsonPath("$.status").value("OPPORTUNITY_DELETED")); // their pending request closed, refunded
        assertThat(body(get(colleague, "/api/v1/notifications")).toString()).contains("OPPORTUNITY_HANDED_OVER");
        delete(poster, "/api/v1/opportunities/" + opp).andExpect(status().isForbidden());           // no longer theirs

        // ---- the last one referring withdraws: the post is removed
        JsonNode last = body(delete(colleague, "/api/v1/offers/" + colleagueOffer).andExpect(status().isOk()));
        assertThat(last.get("postRemoved").asBoolean()).isTrue();
        get(null, "/api/v1/opportunities/" + opp).andExpect(status().isNotFound());

        // ---- "delete post" by the creator while others refer removes only their own part
        long opp2 = post(poster);
        post(colleague, "/api/v1/opportunities/" + opp2 + "/offers", Map.of("price", 150, "capacity", 2)).andExpect(status().isCreated());
        JsonNode d = body(delete(poster, "/api/v1/opportunities/" + opp2).andExpect(status().isOk()));
        assertThat(d.get("postRemoved").asBoolean()).isFalse();
        get(null, "/api/v1/opportunities/" + opp2).andExpect(status().isOk());

        // ---- "I'm done" counts too: once nobody refers, the post goes
        long opp3 = post(poster);
        long thirdOffer = body(post(third, "/api/v1/opportunities/" + opp3 + "/offers", Map.of("price", 150, "capacity", 2))).get("offerId").asLong();
        JsonNode done = body(post(third, "/api/v1/offers/" + thirdOffer + "/clear", Map.of()).andExpect(status().isOk()));
        assertThat(done.get("postRemoved").asBoolean()).isFalse();
        assertThat(done.get("othersReferring").asInt()).isEqualTo(1);
        JsonNode lastDone = body(post(poster, "/api/v1/offers/" + myOffer(poster, opp3) + "/clear", Map.of()).andExpect(status().isOk()));
        assertThat(lastDone.get("postRemoved").asBoolean()).isTrue();
        get(null, "/api/v1/opportunities/" + opp3).andExpect(status().isNotFound());

        // ---- an admin still removes a post with everyone on it (moderation)
        long opp4 = post(poster);
        post(colleague, "/api/v1/opportunities/" + opp4 + "/offers", Map.of("price", 150, "capacity", 2)).andExpect(status().isCreated());
        assertThat(body(delete(admin, "/api/v1/opportunities/" + opp4).andExpect(status().isOk())).get("postRemoved").asBoolean()).isTrue();
        get(null, "/api/v1/opportunities/" + opp4).andExpect(status().isNotFound());
    }

    // ------------------------------------------------------------------ helpers

    private long post(String referrer) throws Exception {
        Map<String, Object> m = new HashMap<>(Map.of("title", "Site Engineer", "specialization", "civil-engineering", "capacity", 2,
                "jobLink", "https://jobs.withdraw.test/" + (++seq) + "/" + System.nanoTime()));
        return body(post(referrer, "/api/v1/opportunities", m).andExpect(status().isCreated())).get("id").asLong();
    }

    private long myOffer(String referrer, long opportunityId) throws Exception {
        for (JsonNode o : body(get(referrer, "/api/v1/referrer/offers"))) {
            if (o.get("opportunity").get("id").asLong() == opportunityId && !o.get("status").asText().equals("DELETED")) return o.get("offerId").asLong();
        }
        throw new AssertionError("no offer on " + opportunityId);
    }

    private List<Long> offerIds(long opp) throws Exception {
        List<Long> out = new java.util.ArrayList<>();
        for (JsonNode c : body(get(null, "/api/v1/opportunities/" + opp + "/offers"))) out.add(c.get("offerId").asLong());
        return out;
    }

    private String candidate() throws Exception {
        int n = ++seq;
        String t = body(post(null, "/api/v1/auth/register", Map.of("username", ("cand" + n + "@withdraw.test").replace("@", "_"), "password", "password123",
                "role", "CANDIDATE", "fullName", "Cand " + n, "linkedinUrl", "linkedin.com/in/withdraw-cand-" + n))).get("accessToken").asText();
        post(t, "/api/v1/candidate/cvs", Map.of("label", "CV", "url", "https://drive.google.com/file/d/w" + n + "/view")).andExpect(status().isCreated());
        return t;
    }

    private String verifiedReferrer(String admin, String company) throws Exception {
        int n = ++seq;
        String email = "ref" + n + "@withdraw.test";
        String t = body(post(null, "/api/v1/auth/register", Map.of("username", (email).replace("@", "_"), "password", "password123", "role", "REFERRER",
                "fullName", "Ref " + n, "linkedinUrl", "linkedin.com/in/withdraw-ref-" + n))).get("accessToken").asText();
        post(t, "/api/v1/referrer/verification", Map.of("companyName", company, "roleTitle", "Engineer")).andExpect(status().isCreated());
        for (JsonNode v : body(get(admin, "/api/v1/admin/verifications"))) {
            if (v.get("username").asText().equals((email).replace("@", "_"))) post(admin, "/api/v1/admin/verifications/" + v.get("id").asLong() + "/approve", Map.of());
        }
        put(t, "/api/v1/referrer/profile", Map.of("displayMode", "PUBLIC", "payoutMode", "PLATFORM")).andExpect(status().isOk());
        return t;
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

    private ResultActions delete(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.delete(url), token));
    }

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.get(url), token));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }
}
