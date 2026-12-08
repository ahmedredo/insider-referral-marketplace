package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.util.ArrayList;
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

/** Jobs of any profession: field → specialization, industry, skills; filters, alerts, and the admin's categories. */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.admin.username=admin_taxo.test", "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class JobTaxonomyIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;
    private int seq;

    @Test
    void anyProfessionCanBePostedFilteredAndFollowed() throws Exception {
        String admin = body(post(null, "/api/v1/auth/login", Map.of("username", "admin_taxo.test", "password", "admin-pass-123"))).get("accessToken").asText();

        // ---- the categories are public and cover more than tech
        JsonNode tx = body(get(null, "/api/v1/taxonomy"));
        JsonNode engineering = byCode(tx.get("fields"), "engineering");
        assertThat(codes(engineering.get("specializations"))).contains("mechanical-engineering", "civil-engineering",
                "electrical-engineering", "other-engineering");
        assertThat(codes(tx.get("fields"))).contains("software-and-it", "finance-and-accounting", "human-resources",
                "marketing-and-communications", "healthcare-and-medical", "other");
        assertThat(codes(tx.get("industries"))).contains("automotive", "oil-and-gas", "banking-and-financial-services");
        assertThat(tx.get("seniorities").toString()).contains("MANAGER", "DIRECTOR");

        // ---- job alerts first, so we can see who is told
        String engAuto = candidate();     // any engineering job in automotive
        alerts(engAuto, Map.of("field", "engineering", "industry", "automotive")).andExpect(status().isOk());
        String civilOnly = candidate();   // only civil engineering
        alerts(civilOnly, Map.of("specialization", "civil-engineering")).andExpect(status().isOk());
        String cad = candidate();         // follows a skill by keyword
        alerts(cad, Map.of("keyword", "solidworks")).andExpect(status().isOk());
        JsonNode saved = body(get(civilOnly, "/api/v1/candidate/interests"));
        assertThat(saved.get(0).get("field").asText()).isEqualTo("engineering");             // the specialization implies its field
        alerts(cad, Map.of("specialization", "civil-engineering", "field", "finance-and-accounting"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_SPECIALIZATION"));
        alerts(cad, Map.of("industry", "nope")).andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_INDUSTRY"));

        // ---- a mechanical engineer's job at a car maker, with skills
        String motors = verifiedReferrer(admin, "Taxo Motors");
        JsonNode mech = body(post(motors, "/api/v1/opportunities", job("HVAC Design Engineer", "mechanical-engineering",
                "automotive", List.of("SolidWorks", "GD&T", " solidworks "))).andExpect(status().isCreated()));
        assertThat(mech.get("field").get("name").asText()).isEqualTo("Engineering");
        assertThat(mech.get("specialization").get("name").asText()).isEqualTo("Mechanical Engineering");
        assertThat(mech.get("industry").get("code").asText()).isEqualTo("automotive");
        assertThat(mech.get("skills").toString()).isEqualTo("[\"GD&T\",\"SolidWorks\"]");    // one SolidWorks, any case
        long motorsId = mech.get("companyId").asLong();
        assertThat(body(get(null, "/api/v1/companies/" + motorsId)).get("industry").get("code").asText()).isEqualTo("automotive");

        // a second post takes the company's industry when none is given
        JsonNode civil = body(post(motors, "/api/v1/opportunities", job("Site Engineer", "civil-engineering", null, List.of()))
                .andExpect(status().isCreated()));
        assertThat(civil.get("industry").get("code").asText()).isEqualTo("automotive");
        post(motors, "/api/v1/opportunities", job("x", "underwater-basket-weaving", null, List.of()))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_SPECIALIZATION"));
        Map<String, Object> bad = job("x", "civil-engineering", null, List.of());
        bad.put("seniority", "WIZARD");
        post(motors, "/api/v1/opportunities", bad).andExpect(status().isBadRequest());

        // ---- a software job at a bank
        String bank = verifiedReferrer(admin, "Taxo Bank");
        JsonNode backend = body(post(bank, "/api/v1/opportunities", job("Payments Engineer", "backend-development",
                "banking-and-financial-services", List.of("Java", "Kafka"))).andExpect(status().isCreated()));
        long bankId = backend.get("companyId").asLong();

        // ---- filters (combined with AND); the companies keep the results to this test's jobs
        String both = "&companyId=";
        assertThat(ids("/api/v1/opportunities?field=engineering" + both + motorsId)).containsExactlyInAnyOrder(mech.get("id").asLong(), civil.get("id").asLong());
        assertThat(ids("/api/v1/opportunities?specialization=civil-engineering" + both + motorsId)).containsExactly(civil.get("id").asLong());
        assertThat(ids("/api/v1/opportunities?field=engineering" + both + bankId)).isEmpty();
        assertThat(ids("/api/v1/opportunities?industry=banking-and-financial-services" + both + bankId)).containsExactly(backend.get("id").asLong());
        assertThat(ids("/api/v1/opportunities?q=solidworks" + both + motorsId)).containsExactly(mech.get("id").asLong());       // skill
        assertThat(ids("/api/v1/opportunities?q=civil" + both + motorsId)).containsExactly(civil.get("id").asLong());           // profession name
        assertThat(ids("/api/v1/opportunities?skill=SOLIDWORKS" + both + motorsId)).containsExactly(mech.get("id").asLong());
        assertThat(ids("/api/v1/opportunities?skill=never-heard-of-it" + both + motorsId)).isEmpty();
        get(null, "/api/v1/opportunities?field=astrology").andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_FIELD"));
        assertThat(body(get(null, "/api/v1/skills?q=solid")).toString()).contains("SolidWorks");

        // ---- who was told
        // two jobs for the same person: one alert ("2 new opportunities…, latest: Site Engineer") that opens the job list
        assertThat(matches(engAuto)).containsExactly("Site Engineer");
        JsonNode engAlert = json.readTree(body(get(engAuto, "/api/v1/notifications")).get(0).get("payloadJson").asText());
        assertThat(engAlert.get("count").asInt()).isEqualTo(2);
        assertThat(engAlert.get("link").asText()).isEqualTo("/opportunities");
        assertThat(matches(civilOnly)).containsExactly("Site Engineer");
        assertThat(matches(cad)).containsExactly("HVAC Design Engineer");

        // ---- the admin adds, renames and hides categories without a release
        JsonNode naval = body(post(admin, "/api/v1/admin/taxonomy/fields/engineering/specializations", Map.of("name", "Naval Engineering"))
                .andExpect(status().isCreated()));
        assertThat(naval.get("code").asText()).isEqualTo("naval-engineering");
        post(admin, "/api/v1/admin/taxonomy/fields/engineering/specializations", Map.of("name", "naval ENGINEERING"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("NAME_EXISTS"));
        assertThat(codes(byCode(body(get(null, "/api/v1/taxonomy")).get("fields"), "engineering").get("specializations"))).contains("naval-engineering");
        put(admin, "/api/v1/admin/taxonomy/specializations/naval-engineering", Map.of("name", "Naval & Marine Engineering", "active", false))
                .andExpect(status().isOk());
        assertThat(codes(byCode(body(get(null, "/api/v1/taxonomy")).get("fields"), "engineering").get("specializations"))).doesNotContain("naval-engineering");
        assertThat(body(get(admin, "/api/v1/admin/taxonomy")).toString()).contains("Naval & Marine Engineering");
        post(motors, "/api/v1/opportunities", job("Ship Engineer", "naval-engineering", null, List.of())).andExpect(status().isBadRequest());

        JsonNode field = body(post(admin, "/api/v1/admin/taxonomy/fields", Map.of("name", "Maritime")).andExpect(status().isCreated()));
        assertThat(codes(field.get("specializations"))).containsExactly("other-maritime");       // every field has an "Other"
        body(post(admin, "/api/v1/admin/taxonomy/industries", Map.of("name", "Shipbuilding")).andExpect(status().isCreated()));
        put(admin, "/api/v1/admin/companies/" + bankId, Map.of("industry", "shipbuilding")).andExpect(jsonPath("$.industry.name").value("Shipbuilding"));
        post(motors, "/api/v1/admin/taxonomy/industries", Map.of("name", "Nope")).andExpect(status().isForbidden());
    }

    // ------------------------------------------------------------------ helpers

    private Map<String, Object> job(String title, String specialization, String industry, List<String> skills) {
        Map<String, Object> m = new HashMap<>(Map.of("title", title, "specialization", specialization, "capacity", 2,
                "jobLink", "https://jobs.taxo.test/" + (++seq) + "/" + System.nanoTime(), "skills", skills));
        if (industry != null) m.put("industry", industry);
        return m;
    }

    private ResultActions alerts(String token, Map<String, Object> alert) throws Exception {
        return put(token, "/api/v1/candidate/interests", Map.of("interests", List.of(alert)));
    }

    private List<String> matches(String token) throws Exception {
        List<String> out = new ArrayList<>();
        for (JsonNode n : body(get(token, "/api/v1/notifications"))) {
            if (n.get("type").asText().equals("NEW_OPPORTUNITY_MATCH")) out.add(json.readTree(n.get("payloadJson").asText()).get("title").asText());
        }
        return out;
    }

    private List<Long> ids(String url) throws Exception {
        List<Long> out = new ArrayList<>();
        for (JsonNode o : body(get(null, url).andExpect(status().isOk())).get("content")) out.add(o.get("id").asLong());
        return out;
    }

    private static JsonNode byCode(JsonNode list, String code) {
        for (JsonNode n : list) if (n.get("code").asText().equals(code)) return n;
        throw new AssertionError("no " + code);
    }

    private static List<String> codes(JsonNode list) {
        List<String> out = new ArrayList<>();
        for (JsonNode n : list) out.add(n.get("code").asText());
        return out;
    }

    private String candidate() throws Exception {
        int n = ++seq;
        return body(post(null, "/api/v1/auth/register", Map.of("username", ("cand" + n + "@taxo.test").replace("@", "_"), "password", "password123",
                "role", "CANDIDATE", "fullName", "Cand " + n, "linkedinUrl", "linkedin.com/in/taxo-cand-" + n))).get("accessToken").asText();
    }

    private String verifiedReferrer(String admin, String company) throws Exception {
        int n = ++seq;
        String email = "ref" + n + "@taxo.test";
        String t = body(post(null, "/api/v1/auth/register", Map.of("username", (email).replace("@", "_"), "password", "password123", "role", "REFERRER",
                "fullName", "Ref " + n, "linkedinUrl", "linkedin.com/in/taxo-ref-" + n))).get("accessToken").asText();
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

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.get(url), token));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }
}
