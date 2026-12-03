package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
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

/** Company search ignores case, a new company waits for an admin, and admins approve or fix names. */
@SpringBootTest(properties = {
        "app.accounts.auto-approve=true",
        "app.admin.username=admin_company.test",
        "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H",
        "app.jobs.interview-confirm-delay=PT1H"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class CompanyIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;

    @Test
    void searchAddApproveRename() throws Exception {
        String admin = token(post(null, "/api/v1/auth/login", Map.of("username", "admin_company.test", "password", "admin-pass-123")));

        // someone adds a company that doesn't exist yet: it waits for approval
        String first = referrer("first@company.test", "first-co");
        post(first, "/api/v1/referrer/verification", Map.of("companyName", "  Zephyr   Labs ", "roleTitle", "Engineer"))
                .andExpect(status().isCreated());
        JsonNode found = body(get(null, "/api/v1/companies?q=zephyr"));
        assertThat(found).hasSize(1);
        assertThat(found.get(0).get("name").asText()).isEqualTo("Zephyr Labs");          // spacing cleaned up
        assertThat(found.get(0).get("approved").asBoolean()).isFalse();
        long zephyr = found.get(0).get("id").asLong();

        // search ignores case and finds names containing the text, names starting with it first
        assertThat(body(get(null, "/api/v1/companies?q=ZEPHYR")).get(0).get("id").asLong()).isEqualTo(zephyr);
        assertThat(body(get(null, "/api/v1/companies?q=labs")).get(0).get("id").asLong()).isEqualTo(zephyr);
        // the public list (filters) shows approved companies only
        assertThat(body(get(null, "/api/v1/companies")).toString()).doesNotContain("Zephyr");

        // another employee types it in different case: same company, no duplicate; or picks it by id
        String second = referrer("second@company.test", "second-co");
        post(second, "/api/v1/referrer/verification", Map.of("companyName", "zephyr labs", "roleTitle", "Designer"))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.companyName").value("Zephyr Labs"));
        String third = referrer("third@company.test", "third-co");
        post(third, "/api/v1/referrer/verification", Map.of("companyId", zephyr, "roleTitle", "PM"))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.companyName").value("Zephyr Labs"));
        assertThat(body(get(null, "/api/v1/companies?q=zephyr"))).hasSize(1);

        // the admin sees it waiting, with how many people use it, and the verification queue flags it as new
        JsonNode pending = body(get(admin, "/api/v1/admin/companies?status=PENDING"));
        JsonNode row = null;
        for (JsonNode c : pending) if (c.get("id").asLong() == zephyr) row = c;
        assertThat(row).isNotNull();
        assertThat(row.get("referrers").asLong()).isEqualTo(3);
        boolean flagged = false;
        for (JsonNode v : body(get(admin, "/api/v1/admin/verifications"))) flagged |= v.get("newCompany").asBoolean();
        assertThat(flagged).isTrue();

        // the admin fixes the name; can't reuse another company's name (in any case)
        String other = referrer("other@company.test", "other-co");
        post(other, "/api/v1/referrer/verification", Map.of("companyName", "Quanta Soft", "roleTitle", "Engineer"))
                .andExpect(status().isCreated());
        put(admin, "/api/v1/admin/companies/" + zephyr, Map.of("name", "QUANTA soft"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("COMPANY_EXISTS"));
        put(admin, "/api/v1/admin/companies/" + zephyr, Map.of("name", "Zephyr Labs Egypt"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.name").value("Zephyr Labs Egypt"));
        get(first, "/api/v1/referrer/verification").andExpect(jsonPath("$.companyName").value("Zephyr Labs Egypt"));

        // approving a referrer's LinkedIn check approves their new company too
        long quanta = body(get(null, "/api/v1/companies?q=quanta")).get(0).get("id").asLong();
        for (JsonNode v : body(get(admin, "/api/v1/admin/verifications"))) {
            if (v.get("username").asText().equals(("other@company.test").replace("@", "_"))) {
                post(admin, "/api/v1/admin/verifications/" + v.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());
            }
        }
        assertThat(body(get(null, "/api/v1/companies?q=quanta")).get(0).get("approved").asBoolean()).isTrue();
        assertThat(body(get(null, "/api/v1/companies")).toString()).contains("Quanta Soft");

        // or the admin approves it directly
        post(admin, "/api/v1/admin/companies/" + zephyr + "/approve", Map.of()).andExpect(jsonPath("$.status").value("APPROVED"));
        assertThat(body(get(null, "/api/v1/companies")).toString()).contains("Zephyr Labs Egypt");
        assertThat(quanta).isNotEqualTo(zephyr);

        // only admins manage companies
        get(first, "/api/v1/admin/companies").andExpect(status().isForbidden());
    }

    // ------------------------------------------------------------------ helpers

    private String referrer(String email, String linkedin) throws Exception {
        return token(post(null, "/api/v1/auth/register", Map.of("username", (email).replace("@", "_"), "password", "password123", "role", "REFERRER",
                "fullName", "Ref " + linkedin, "linkedinUrl", "linkedin.com/in/" + linkedin)));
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
}
