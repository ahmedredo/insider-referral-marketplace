package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.file.StorageService;

/**
 * Account review: new accounts wait for an admin; referrers show a unique nickname and nickname picture when
 * anonymous; job seekers show their photo; the admin lists people by role and approves or rejects with a reason.
 */
@SpringBootTest(properties = {
        "app.admin.username=admin_review.test",
        "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H",
        "app.jobs.interview-confirm-delay=PT1H"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class AccountReviewIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @MockBean StorageService storage;

    @Test
    void reviewNicknamesPhotosAndAdminList() throws Exception {
        when(storage.presignedGetUrl(anyString(), any())).thenReturn("https://files.local/signed");
        String admin = token(post(null, "/api/v1/auth/login", Map.of("username", "admin_review.test", "password", "admin-pass-123")));

        // ---- a referrer: the LinkedIn check by the admin approves the account too
        String ref = register("ref@review.test", "REFERRER", "Mona Real-Name", "mona-real");
        get(ref, "/api/v1/me").andExpect(jsonPath("$.approvalStatus").value("PENDING"));
        assertThat(notifs(admin)).contains("ADMIN_ACCOUNT_TO_REVIEW");                     // the admin hears about new accounts
        post(ref, "/api/v1/referrer/verification", Map.of("companyName", "Initech Review", "roleTitle", "Engineer")).andExpect(status().isCreated());
        assertThat(notifs(admin)).contains("ADMIN_VERIFICATION_TO_REVIEW").contains("Initech Review");
        for (JsonNode v : body(get(admin, "/api/v1/admin/verifications"))) {
            post(admin, "/api/v1/admin/verifications/" + v.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());
        }
        get(ref, "/api/v1/me").andExpect(jsonPath("$.approvalStatus").value("APPROVED"));

        // anonymous needs a unique nickname; suggestions are offered
        put(ref, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "payoutMode", "PLATFORM"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("NICKNAME_REQUIRED"));
        JsonNode suggestions = body(get(ref, "/api/v1/referrer/nickname-suggestions"));
        assertThat(suggestions.size()).isGreaterThan(0);
        assertThat(suggestions.get(0).asText()).matches("[A-Z][a-z]+ [A-Z][a-z]+");
        long nickPhoto = upload(ref);
        put(ref, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "payoutMode", "PLATFORM",
                "nickname", "Ginger Cat", "nickPhotoFileId", nickPhoto))
                .andExpect(status().isOk()).andExpect(jsonPath("$.nickname").value("Ginger Cat"));
        long realPhoto = upload(ref);   // the real photo stays on the profile, hidden while anonymous
        put(ref, "/api/v1/referrer/profile", Map.of("photoFileId", realPhoto)).andExpect(status().isOk());

        String ref2 = register("ref2@review.test", "REFERRER", "Other Person", "other-person");
        put(ref2, "/api/v1/referrer/profile", Map.of("nickname", "ginger  CAT"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("NICKNAME_TAKEN"));
        put(ref2, "/api/v1/referrer/profile", Map.of("nickname", "<b>"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_NICKNAME"));
        // a nickname can't be your own real name (whole, reordered, a part of it, or with extras around it) ...
        for (String own : new String[] {"Other Person", "person  OTHER", "Person", "Other Person 7"}) {
            put(ref2, "/api/v1/referrer/profile", Map.of("nickname", own))
                    .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("NICKNAME_IS_YOUR_NAME"));
        }
        // ... nor someone else's real name (a neutral message: it doesn't confirm that person has an account)
        put(ref2, "/api/v1/referrer/profile", Map.of("nickname", "mona real-name"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("NICKNAME_NOT_ALLOWED"));
        // sharing one word with your name is fine
        put(ref2, "/api/v1/referrer/profile", Map.of("nickname", "Other Fox"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.nickname").value("Other Fox"));

        long opp = body(post(ref, "/api/v1/opportunities", Map.of("title", "SRE", "specialization", "devops-and-cloud",
                "jobLink", "https://careers.initech-review.test/jobs/77", "capacity", 3))).get("id").asLong();
        JsonNode card = body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0);
        assertThat(card.get("referrer").get("displayName").asText()).isEqualTo("Ginger Cat");
        assertThat(card.get("referrer").get("photoFileId").asLong()).isEqualTo(nickPhoto);
        assertThat(card.toString()).doesNotContain("Mona").doesNotContain("mona-real");
        long offer = card.get("offerId").asLong();

        // the job title can be hidden from job seekers; the company stays
        assertThat(card.get("referrer").get("roleTitle").asText()).isEqualTo("Engineer");
        put(ref, "/api/v1/referrer/profile", Map.of("showRoleTitle", false)).andExpect(jsonPath("$.showRoleTitle").value(false));
        JsonNode hidden = body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0).get("referrer");
        assertThat(hidden.has("roleTitle")).isFalse();
        assertThat(hidden.get("companyName").asText()).isEqualTo("Initech Review");
        put(ref, "/api/v1/referrer/profile", Map.of("showRoleTitle", true)).andExpect(status().isOk());

        // ---- a job seeker: real name + photo, but can't send requests before approval
        String cand = register("cand@review.test", "CANDIDATE", "Karim Seeker", "karim-seeker");
        long candPhoto = upload(cand);
        put(cand, "/api/v1/candidate/profile", Map.of("photoFileId", candPhoto)).andExpect(jsonPath("$.photoFileId").value(candPhoto));
        post(cand, "/api/v1/candidate/cvs", Map.of("label", "Backend", "url", "https://drive.google.com/file/d/k/view"))
                .andExpect(status().isCreated());
        post(cand, "/api/v1/requests", Map.of("offerId", offer))
                .andExpect(status().isForbidden()).andExpect(jsonPath("$.code").value("ACCOUNT_NOT_APPROVED"));

        // ---- the admin's list: by role, by "both", by review status, with names, nickname, company, photos
        JsonNode referrers = body(get(admin, "/api/v1/admin/users?role=REFERRER")).get("content");
        JsonNode mona = find(referrers, "ref@review.test");
        assertThat(mona.get("referrerName").asText()).isEqualTo("Mona Real-Name");
        assertThat(mona.get("nickname").asText()).isEqualTo("Ginger Cat");
        assertThat(mona.get("companyName").asText()).isEqualTo("Initech Review");
        assertThat(mona.get("nickPhotoFileId").asLong()).isEqualTo(nickPhoto);
        assertThat(mona.get("linkedinUrl").asText()).contains("mona-real");
        JsonNode pending = body(get(admin, "/api/v1/admin/users?approval=PENDING")).get("content");
        assertThat(find(pending, "cand@review.test").get("candidatePhotoFileId").asLong()).isEqualTo(candPhoto);
        assertThat(pending.toString()).doesNotContain("ref@review.test");
        // every referrer can also look for a job, so referrers show up under "both"; a job seeker alone doesn't
        assertThat(body(get(admin, "/api/v1/admin/users?both=true")).get("content").toString())
                .contains("ref@review.test".replace("@", "_")).doesNotContain("cand@review.test".replace("@", "_"));

        // ---- reject with a reason; the user is told and sees why
        long candId = body(get(cand, "/api/v1/me")).get("id").asLong();
        post(admin, "/api/v1/admin/users/" + candId + "/reject", Map.of("reason", "OTHER"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("NOTE_REQUIRED"));
        post(admin, "/api/v1/admin/users/" + candId + "/reject", Map.of("reason", "NAME_MISMATCH",
                "note", "Your LinkedIn says Karim S. Mahmoud")).andExpect(jsonPath("$.approvalStatus").value("REJECTED"));
        get(cand, "/api/v1/me").andExpect(jsonPath("$.approvalStatus").value("REJECTED"))
                .andExpect(jsonPath("$.approvalReason").value("NAME_MISMATCH"))
                .andExpect(jsonPath("$.approvalNote").value("Your LinkedIn says Karim S. Mahmoud"));
        assertThat(types(cand)).contains("ACCOUNT_REJECTED");

        // fix the name, ask again, get approved, and now requests work
        put(cand, "/api/v1/candidate/profile", Map.of("fullName", "Karim S. Mahmoud")).andExpect(status().isOk());
        post(cand, "/api/v1/me/review-again", Map.of()).andExpect(jsonPath("$.approvalStatus").value("PENDING"));
        post(cand, "/api/v1/me/review-again", Map.of()).andExpect(status().isConflict());
        assertThat(notifs(admin)).contains("Karim S. Mahmoud").contains("\\\"again\\\":true");   // asked again, grouped
        post(admin, "/api/v1/admin/users/" + candId + "/approve", Map.of()).andExpect(jsonPath("$.approvalStatus").value("APPROVED"));
        assertThat(types(cand)).contains("ACCOUNT_APPROVED");
        assertThat(notifs(cand)).contains("CANDIDATE").contains("/opportunities");          // "you can start searching"
        long req = body(post(cand, "/api/v1/requests", Map.of("offerId", offer)).andExpect(status().isCreated())).get("id").asLong();

        // the employee sees the job seeker's real name and photo
        get(ref, "/api/v1/requests/" + req).andExpect(jsonPath("$.candidate.fullName").value("Karim S. Mahmoud"))
                .andExpect(jsonPath("$.candidate.photoFileId").value(candPhoto));

        // ---- profile pictures only where the app shows them (photo ids are sequential: no guessing others')
        String photo = "/api/v1/files/%d/download-url";
        get(ref, photo.formatted(candPhoto)).andExpect(status().isOk());              // the employee the request went to
        get(ref2, photo.formatted(candPhoto)).andExpect(status().isForbidden());      // anyone else: no
        get(cand, photo.formatted(nickPhoto)).andExpect(status().isOk());             // the nickname picture is public
        get(cand, photo.formatted(realPhoto)).andExpect(status().isForbidden());      // an anonymous referrer's real face is not
        get(ref, photo.formatted(realPhoto)).andExpect(status().isOk());              // the owner
        get(admin, photo.formatted(realPhoto)).andExpect(status().isOk());            // the admin
        put(ref, "/api/v1/referrer/profile", Map.of("displayMode", "PUBLIC")).andExpect(status().isOk());
        get(cand, photo.formatted(realPhoto)).andExpect(status().isOk());             // shown once the referrer goes public
        put(ref, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS")).andExpect(status().isOk());
        get(cand, photo.formatted(realPhoto)).andExpect(status().isForbidden());

        // a person can't review themselves via these endpoints, and admins aren't reviewed
        post(cand, "/api/v1/admin/users/" + candId + "/approve", Map.of()).andExpect(status().isForbidden());
        // 403 with a body, not 401 (a 401 makes the web app sign the user out)
        get(cand, "/api/v1/admin/users").andExpect(status().isForbidden()).andExpect(jsonPath("$.code").value("FORBIDDEN"));
    }

    // ------------------------------------------------------------------ helpers

    private String notifs(String token) throws Exception {
        return body(get(token, "/api/v1/notifications")).toString();
    }

    private static JsonNode find(JsonNode list, String email) {
        for (JsonNode n : list) if (n.get("username").asText().equals(email.replace("@", "_"))) return n;
        throw new AssertionError("no user " + email + " in " + list);
    }

    private List<String> types(String token) throws Exception {
        List<String> out = new java.util.ArrayList<>();
        for (JsonNode n : body(get(token, "/api/v1/notifications"))) out.add(n.get("type").asText());
        return out;
    }

    private String register(String email, String role, String name, String linkedin) throws Exception {
        return token(post(null, "/api/v1/auth/register", Map.of("username", email.replace("@", "_"), "password", "password123", "role", role,
                "fullName", name, "linkedinUrl", "linkedin.com/in/" + linkedin)));
    }

    private long upload(String token) throws Exception {
        byte[] png = {(byte) 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0};
        MockMultipartFile file = new MockMultipartFile("file", "p.png", "image/png", png);
        return body(mvc.perform(multipart("/api/v1/files").file(file).param("purpose", "PHOTO")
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
}
