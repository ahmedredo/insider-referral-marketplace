package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

/**
 * Settings: "Report a problem" / "Suggest an improvement" reach the admins, who reply (an alert to the person) or
 * mark it done; and the Instagram / Facebook links for "Follow us", set by the admins and readable by anyone.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true",
        "app.admin.username=admin_fb_test.local",
        "app.admin.password=admin-pass-123"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class FeedbackAndLinksIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;

    @Test
    void feedbackReachesTheAdminsAndTheReplyReachesThePerson() throws Exception {
        String admin = login("admin_fb_test.local", "admin-pass-123");
        String user = register("CANDIDATE", "fb_user_test.local", "Feedback User", "linkedin.com/in/fb-user");

        post(null, "/api/v1/feedback", Map.of("kind", "PROBLEM", "message", "x")).andExpect(status().isUnauthorized());
        post(user, "/api/v1/feedback", Map.of("kind", "PROBLEM", "message", "  "))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("MESSAGE_REQUIRED"));
        post(user, "/api/v1/feedback", Map.of("message", "No kind"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("KIND_REQUIRED"));
        long id = body(post(user, "/api/v1/feedback", Map.of("kind", "PROBLEM", "message", " The chat doesn't load ", "platform", "ios"))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.status").value("OPEN"))).get("id").asLong();
        long other = body(post(user, "/api/v1/feedback", Map.of("kind", "SUGGESTION", "message", "Dark mode on web", "platform", "nope"))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.platform").doesNotExist())).get("id").asLong();

        // only admins see the list
        get(user, "/api/v1/admin/feedback").andExpect(status().isForbidden());
        JsonNode open = body(get(admin, "/api/v1/admin/feedback").andExpect(status().isOk()));
        JsonNode row = null;
        for (JsonNode n : open) if (n.get("feedback").get("id").asLong() == id) row = n;
        assertThat(row).isNotNull();
        assertThat(row.get("feedback").get("message").asText()).isEqualTo("The chat doesn't load");
        assertThat(row.get("username").asText()).isEqualTo("fb_user_test.local");
        assertThat(types(admin)).contains("ADMIN_NEW_FEEDBACK");

        post(admin, "/api/v1/admin/feedback/" + id + "/reply", Map.of("reply", " "))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("REPLY_REQUIRED"));
        post(admin, "/api/v1/admin/feedback/" + id + "/reply", Map.of("reply", "Fixed in the next update, thanks!"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.status").value("DONE"));
        post(admin, "/api/v1/admin/feedback/" + id + "/reply", Map.of("reply", "Again"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("FEEDBACK_CLOSED"));
        assertThat(types(user)).contains("FEEDBACK_REPLY");
        JsonNode alert = null;
        for (JsonNode n : body(get(user, "/api/v1/notifications"))) if (n.get("type").asText().equals("FEEDBACK_REPLY")) alert = n;
        assertThat(alert.toString()).contains("/settings/messages");

        // "Your messages": what I sent, newest first, with the reply; new until I open the page
        JsonNode mine = body(get(user, "/api/v1/feedback/mine").andExpect(status().isOk()));
        assertThat(mine).hasSize(2);
        assertThat(mine.get(1).get("id").asLong()).isEqualTo(id);
        assertThat(mine.get(1).get("reply").asText()).isEqualTo("Fixed in the next update, thanks!");
        assertThat(mine.get(1).get("replyNew").asBoolean()).isTrue();
        assertThat(mine.get(0).get("replyNew").asBoolean()).isFalse();
        post(user, "/api/v1/feedback/mine/seen", Map.of()).andExpect(status().isNoContent());
        assertThat(body(get(user, "/api/v1/feedback/mine")).get(1).get("replyNew").asBoolean()).isFalse();
        // nobody else sees them
        String other2 = register("CANDIDATE", "fb_other_test.local", "Other User", "linkedin.com/in/fb-other");
        assertThat(body(get(other2, "/api/v1/feedback/mine"))).isEmpty();

        post(admin, "/api/v1/admin/feedback/" + other + "/done", Map.of()).andExpect(jsonPath("$.status").value("DONE"));
        boolean listed = false;
        for (JsonNode n : body(get(admin, "/api/v1/admin/feedback?status=DONE"))) listed |= n.get("feedback").get("id").asLong() == other;
        assertThat(listed).isTrue();
    }

    @Test
    void followUsLinksAreSetByAdminsAndPublic() throws Exception {
        String admin = login("admin_fb_test.local", "admin-pass-123");
        try {
            get(null, "/api/v1/public/links").andExpect(status().isOk()).andExpect(jsonPath("$.instagram").doesNotExist());
            put(admin, "/api/v1/admin/settings", Map.of("social.instagramUrl", "https://evil.example/x"))
                    .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_INSTAGRAM_URL"));
            put(admin, "/api/v1/admin/settings", Map.of("social.facebookUrl", "javascript:alert(1)"))
                    .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_FACEBOOK_URL"));
            put(admin, "/api/v1/admin/settings", Map.of("social.instagramUrl", " https://www.instagram.com/prolink ",
                    "social.facebookUrl", "https://www.facebook.com/prolink")).andExpect(status().isOk());
            get(null, "/api/v1/public/links")
                    .andExpect(jsonPath("$.instagram").value("https://www.instagram.com/prolink"))
                    .andExpect(jsonPath("$.facebook").value("https://www.facebook.com/prolink"));
        } finally {
            put(admin, "/api/v1/admin/settings", Map.of("social.instagramUrl", "", "social.facebookUrl", ""));
        }
    }

    private java.util.List<String> types(String token) throws Exception {
        java.util.List<String> out = new java.util.ArrayList<>();
        for (JsonNode n : body(get(token, "/api/v1/notifications"))) out.add(n.get("type").asText());
        return out;
    }

    private String register(String role, String username, String name, String linkedin) throws Exception {
        return body(post(null, "/api/v1/auth/register", Map.of("username", username, "password", "password123",
                "role", role, "fullName", name, "linkedinUrl", linkedin)).andExpect(status().isCreated())).get("accessToken").asText();
    }

    private String login(String username, String password) throws Exception {
        return body(post(null, "/api/v1/auth/login", Map.of("username", username, "password", password))
                .andExpect(status().isOk())).get("accessToken").asText();
    }

    private ResultActions post(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.post(url), token)
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions put(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.put(url), token)
                .contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
    }

    private ResultActions get(String token, String url) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.get(url), token));
    }

    private static MockHttpServletRequestBuilder auth(MockHttpServletRequestBuilder b, String token) {
        return token == null ? b : b.header("Authorization", "Bearer " + token);
    }

    private JsonNode body(ResultActions r) throws Exception {
        return json.readTree(r.andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8));
    }
}
