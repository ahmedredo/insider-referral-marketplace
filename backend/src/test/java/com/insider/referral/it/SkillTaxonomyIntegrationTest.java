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

/**
 * One shared skill list: any spelling picks the same skill, close spellings are suggested (never merged on their
 * own), new skills wait for review, broader skills find narrower ones, and admins merge, link and relate.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", "app.admin.username=admin_skills.test", "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H", "app.jobs.interview-confirm-delay=PT1H"})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class SkillTaxonomyIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;
    private int seq;

    @Test
    void oneSharedSkillList() throws Exception {
        String admin = body(post(null, "/api/v1/auth/login", Map.of("username", "admin_skills.test", "password", "admin-pass-123"))).get("accessToken").asText();

        // ---- suggestions: any spelling, typical skills for the profession first
        JsonNode sb = body(get(null, "/api/v1/skills?q=springboot"));
        assertThat(sb.get(0).get("name").asText()).isEqualTo("Spring Boot");
        assertThat(names(get(null, "/api/v1/skills?q=spring"))).contains("Spring Framework", "Spring Boot", "Spring Security");
        assertThat(names(get(null, "/api/v1/skills?q=k8s"))).containsExactly("Kubernetes");
        assertThat(body(get(null, "/api/v1/skills?q=k8s")).get(0).get("matchedAlias").asText()).isEqualTo("k8s");
        assertThat(names(get(null, "/api/v1/skills?specialization=backend-development"))).contains("Java", "Spring Boot", "SQL");
        assertThat(names(get(null, "/api/v1/skills?specialization=civil-engineering"))).contains("AutoCAD").doesNotContain("Java");

        // ---- checks before adding a new one
        JsonNode same = body(get(null, "/api/v1/skills/check?name=Spring-Boot"));
        assertThat(same.get("match").get("name").asText()).isEqualTo("Spring Boot");
        JsonNode typo = body(get(null, "/api/v1/skills/check?name=Javascrpt"));
        assertThat(typo.hasNonNull("match")).isFalse();
        assertThat(names(typo.get("didYouMean"))).contains("JavaScript").doesNotContain("Java");      // Java ≠ JavaScript
        JsonNode title = body(get(null, "/api/v1/skills/check?name=Java Developer"));
        assertThat(title.get("looksLikeTitle").asBoolean()).isTrue();
        assertThat(title.get("titleHint").get("name").asText()).isEqualTo("Java");
        assertThat(body(get(null, "/api/v1/skills/check?name=Java 17")).get("match").get("name").asText()).isEqualTo("Java"); // no versions

        // ---- relations
        JsonNode g = body(get(null, "/api/v1/skills/graph?name=spring boot"));
        assertThat(names(g.get("broader"))).containsExactly("Spring Framework");
        assertThat(names(g.get("related"))).contains("Hibernate");
        assertThat(names(body(get(null, "/api/v1/skills/graph?name=Spring")).get("narrower"))).contains("Spring Boot", "Spring MVC");

        // ---- a job's skills: any spelling becomes the shared skill; a new one waits for review; titles are refused
        String ref = verifiedReferrer(admin, "Skills Co");
        JsonNode job = body(post(ref, "/api/v1/opportunities", job("Payments Engineer", "backend-development",
                List.of("springboot", "JAVA", "Quarkus Magic", " spring  boot "))).andExpect(status().isCreated()));
        assertThat(job.get("skills").toString()).isEqualTo("[\"Java\",\"Quarkus Magic\",\"Spring Boot\"]");
        long companyId = job.get("companyId").asLong();
        assertThat(names(get(null, "/api/v1/skills?q=quarkus"))).isEmpty();                          // not suggested while pending
        assertThat(body(get(admin, "/api/v1/notifications")).toString()).contains("ADMIN_SKILL_TO_REVIEW").contains("Quarkus Magic");
        post(ref, "/api/v1/opportunities", job("x", "backend-development", List.of("Java Developer")))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("LOOKS_LIKE_TITLE"));
        JsonNode frameworkOnly = body(post(ref, "/api/v1/opportunities", job("Legacy Engineer", "backend-development",
                List.of("Spring Framework"))).andExpect(status().isCreated()));

        // ---- filters: a broader skill finds the narrower ones, not the other way round; any spelling searches
        String c = "&companyId=" + companyId;
        assertThat(ids("/api/v1/opportunities?skill=Spring" + c)).containsExactlyInAnyOrder(job.get("id").asLong(), frameworkOnly.get("id").asLong());
        assertThat(ids("/api/v1/opportunities?skill=spring-boot" + c)).containsExactly(job.get("id").asLong());
        assertThat(ids("/api/v1/opportunities?skill=Java" + c)).containsExactlyInAnyOrder(job.get("id").asLong(), frameworkOnly.get("id").asLong());
        assertThat(ids("/api/v1/opportunities?q=springboot" + c)).containsExactly(job.get("id").asLong());
        assertThat(ids("/api/v1/opportunities?skill=nothing-like-this" + c)).isEmpty();

        // ---- three different people using a pending skill approve it
        for (int i = 0; i < 2; i++) {
            String other = verifiedReferrer(admin, "Skills Co " + i);
            post(other, "/api/v1/opportunities", job("Job " + i, "backend-development", List.of("quarkus-magic"))).andExpect(status().isCreated());
        }
        assertThat(names(get(null, "/api/v1/skills?q=quarkus"))).containsExactly("Quarkus Magic");

        // ---- the admin: review list, merge a duplicate, spellings, relations without loops, profession links
        String dup = verifiedReferrer(admin, "Skills Dup Co");
        post(dup, "/api/v1/opportunities", job("Dup", "backend-development", List.of("Kwarkus"))).andExpect(status().isCreated());
        JsonNode pending = body(get(admin, "/api/v1/admin/skills?status=PENDING"));
        long kwarkus = idOf(pending, "Kwarkus");
        long quarkus = body(post(admin, "/api/v1/admin/skills", Map.of("name", "Quarkus", "type", "TOOL")).andExpect(status().isCreated()))
                .get("skill").get("id").asLong();
        post(admin, "/api/v1/admin/skills", Map.of("name", "quarkus")).andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("SKILL_EXISTS"));
        JsonNode merged = body(post(admin, "/api/v1/admin/skills/" + kwarkus + "/merge", Map.of("intoId", quarkus)).andExpect(status().isOk()));
        assertThat(merged.get("skill").get("aliases").toString()).contains("Kwarkus");
        assertThat(body(get(null, "/api/v1/skills/check?name=kwarkus")).get("match").get("name").asText()).isEqualTo("Quarkus");
        assertThat(ids("/api/v1/opportunities?skill=Quarkus")).isNotEmpty();                                  // its jobs moved over

        long java = idOf(body(get(admin, "/api/v1/admin/skills?q=java")), "Java");
        post(admin, "/api/v1/admin/skills/" + quarkus + "/relations", Map.of("type", "BROADER", "otherId", java)).andExpect(status().isOk());
        post(admin, "/api/v1/admin/skills/" + java + "/relations", Map.of("type", "BROADER", "otherId", quarkus))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("SKILL_RELATION_CYCLE"));
        assertThat(names(body(get(null, "/api/v1/skills/graph?name=Quarkus")).get("broader"))).containsExactly("Java");
        post(admin, "/api/v1/admin/skills/" + quarkus + "/aliases", Map.of("alias", "Quarkus.io")).andExpect(status().isOk());
        post(admin, "/api/v1/admin/skills/" + quarkus + "/aliases", Map.of("alias", "springboot"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("ALIAS_TAKEN"));
        put(admin, "/api/v1/admin/skills/" + quarkus + "/specializations/backend-development", Map.of("weight", 6)).andExpect(status().isOk());
        assertThat(names(get(null, "/api/v1/skills?specialization=backend-development"))).contains("Quarkus");
        JsonNode detail = body(get(admin, "/api/v1/admin/skills/" + quarkus));
        assertThat(detail.get("specializations").get(0).get("code").asText()).isEqualTo("backend-development");

        // a pending skill that isn't a skill at all is deleted, and leaves the jobs
        post(dup, "/api/v1/opportunities", job("Spam", "backend-development", List.of("Buy Cheap Stuff"))).andExpect(status().isCreated());
        long spam = idOf(body(get(admin, "/api/v1/admin/skills?status=PENDING")), "Buy Cheap Stuff");
        delete(admin, "/api/v1/admin/skills/" + spam).andExpect(status().isNoContent());
        assertThat(body(get(null, "/api/v1/skills/check?name=Buy Cheap Stuff")).hasNonNull("match")).isFalse();
        get(ref, "/api/v1/admin/skills").andExpect(status().isForbidden());
    }

    // ------------------------------------------------------------------ helpers

    private Map<String, Object> job(String title, String specialization, List<String> skills) {
        return new HashMap<>(Map.of("title", title, "specialization", specialization, "capacity", 2,
                "jobLink", "https://jobs.skills.test/" + (++seq) + "/" + System.nanoTime(), "skills", skills));
    }

    private List<String> names(ResultActions r) throws Exception { return names(body(r.andExpect(status().isOk()))); }

    private static List<String> names(JsonNode list) {
        List<String> out = new ArrayList<>();
        for (JsonNode n : list) out.add(n.get("name").asText());
        return out;
    }

    private static long idOf(JsonNode list, String name) {
        for (JsonNode n : list) if (n.get("name").asText().equals(name)) return n.get("id").asLong();
        throw new AssertionError("no " + name + " in " + list);
    }

    private List<Long> ids(String url) throws Exception {
        List<Long> out = new ArrayList<>();
        for (JsonNode o : body(get(null, url).andExpect(status().isOk())).get("content")) out.add(o.get("id").asLong());
        return out;
    }

    private String verifiedReferrer(String admin, String company) throws Exception {
        int n = ++seq;
        String email = "ref" + n + "@skills.test";
        String t = body(post(null, "/api/v1/auth/register", Map.of("username", (email).replace("@", "_"), "password", "password123", "role", "REFERRER",
                "fullName", "Ref " + n, "linkedinUrl", "linkedin.com/in/skills-ref-" + n))).get("accessToken").asText();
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
