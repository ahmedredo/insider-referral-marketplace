package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.chat.ChatService;
import com.insider.referral.file.StorageService;
import com.insider.referral.request.ReferralRequestService.Actor;

/** Chat inbox, unread counts, "seen", one grouped notification per conversation, edit, delete, typing. */
@SpringBootTest(properties = {"app.accounts.auto-approve=true", 
        "app.admin.username=admin_chat.test",
        "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H",
        "app.jobs.interview-confirm-delay=PT1H"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class ChatInboxIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired ChatService chatService;
    @Autowired javax.sql.DataSource dataSource;
    @MockBean StorageService storage;
    @MockBean SimpMessagingTemplate ws;

    @Test
    void inboxUnreadSeenGroupingEditDeleteTyping() throws Exception {
        when(storage.presignedGetUrl(anyString(), any())).thenReturn("https://files.local/signed");
        String admin = token(post(null, "/api/v1/auth/login", Map.of("username", "admin_chat.test", "password", "admin-pass-123")));
        String ref = verifiedReferrer(admin, "ref@chat.test", "Initrode");
        String cand = candidate("cand@chat.test");
        long refId = body(get(ref, "/api/v1/me")).get("id").asLong();
        long candId = body(get(cand, "/api/v1/me")).get("id").asLong();

        long opp = body(post(ref, "/api/v1/opportunities", Map.of("title", "SRE", "specialization", "devops-and-cloud",
                "jobLink", "https://initrode.test/jobs/1", "capacity", 3))).get("id").asLong();
        long offer = body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0).get("offerId").asLong();
        long req = body(post(cand, "/api/v1/requests", Map.of("offerId", offer, "message", "Solved 300 LeetCode problems"))).get("id").asLong();
        String chat = "/api/v1/requests/" + req + "/chat";

        // not in the inbox until the referrer opens the request
        assertThat(body(get(cand, "/api/v1/chats"))).isEmpty();
        post(ref, "/api/v1/requests/" + req + "/open", Map.of()).andExpect(status().isOk());
        assertThat(body(get(cand, "/api/v1/chats"))).hasSize(1);

        // three messages -> one notification saying 3, unread 3
        long m1 = body(post(ref, chat, Map.of("body", "Hi"))).get("id").asLong();
        post(ref, chat, Map.of("body", "Apply on the company site first")).andExpect(status().isCreated());
        long m3 = body(post(ref, chat, Map.of("body", "Then send me the application number"))).get("id").asLong();
        List<JsonNode> chatNotifs = chatNotifications(cand);
        assertThat(chatNotifs).hasSize(1);
        assertThat(chatNotifs.get(0).get("payloadJson").asText()).contains("\"count\":3");
        get(cand, "/api/v1/chats/unread-count").andExpect(jsonPath("$.count").value(3));
        JsonNode inbox = body(get(cand, "/api/v1/chats"));
        assertThat(inbox.get(0).get("unread").asLong()).isEqualTo(3);
        assertThat(inbox.get(0).get("lastMessage").get("body").asText()).isEqualTo("Then send me the application number");
        assertThat(inbox.get(0).get("request").get("id").asLong()).isEqualTo(req);
        assertThat(inbox.get(0).get("writable").asBoolean()).isTrue();
        // the referrer's own messages aren't seen yet, and the referrer has nothing unread
        assertThat(body(get(ref, chat)).get(2).get("seen").asBoolean()).isFalse();
        get(ref, "/api/v1/chats/unread-count").andExpect(jsonPath("$.count").value(0));

        // the candidate reads: unread 0, the notification is cleared, the referrer sees "seen" and gets a receipt
        post(cand, chat + "/read", Map.of()).andExpect(jsonPath("$.lastReadId").value(m3));
        get(cand, "/api/v1/chats/unread-count").andExpect(jsonPath("$.count").value(0));
        assertThat(absent(chatNotifications(cand).get(0), "readAt")).isFalse();
        JsonNode refView = body(get(ref, chat));
        assertThat(refView.get(0).get("seen").asBoolean()).isTrue();
        assertThat(refView.get(2).get("seen").asBoolean()).isTrue();
        verify(ws, timeout(2000)).convertAndSendToUser(eq(String.valueOf(refId)), eq("/queue/chat-read"), any());

        // a new message after reading starts a fresh notification
        post(ref, chat, Map.of("body", "Any news?")).andExpect(status().isCreated());
        List<JsonNode> again = chatNotifications(cand);
        assertThat(again).hasSize(2);
        assertThat(again.get(0).get("payloadJson").asText()).contains("\"count\":1");

        // replying clears your own chat notification too
        long mine = body(post(cand, chat, Map.of("body", "Call me 010 1234 5678"))).get("id").asLong();
        assertThat(absent(chatNotifications(cand).get(0), "readAt")).isFalse();

        // edit: own message only, re-masked, original kept for admins
        patch(ref, chat + "/" + mine, Map.of("body", "x")).andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("NOT_YOUR_MESSAGE"));
        patch(cand, chat + "/" + mine, Map.of("body", "Applied! number 98765, mail me at a@b.com"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.editedAt").isNotEmpty())
                .andExpect(jsonPath("$.body").value("Applied! number 98765, mail me at [hidden]"));
        JsonNode edited = last(body(get(ref, chat)));
        assertThat(edited.get("body").asText()).contains("[hidden]");
        assertThat(absent(edited, "originalBody")).isTrue();                     // parties don't see the first version

        // after 15 minutes it can't be edited any more
        try (var c = dataSource.getConnection();
             var st = c.prepareStatement("update chat_messages set created_at = now() - interval '20 minutes' where id = ?")) {
            st.setLong(1, mine);
            st.executeUpdate();
        }
        patch(cand, chat + "/" + mine, Map.of("body", "again")).andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("EDIT_WINDOW_PASSED"));

        // delete: gone for the parties, still visible to admins
        delete(cand, chat + "/" + mine).andExpect(status().isOk()).andExpect(jsonPath("$.deleted").value(true));
        JsonNode gone = byId(body(get(ref, chat)), mine);
        assertThat(gone.get("deleted").asBoolean()).isTrue();
        assertThat(absent(gone, "body")).isTrue();
        delete(cand, chat + "/" + mine).andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("MESSAGE_DELETED"));
        JsonNode adminView = byId(body(get(admin, chat)), mine);
        assertThat(adminView.get("body").asText()).contains("Applied!");
        assertThat(adminView.get("originalBody").asText()).contains("Call me [hidden]");
        assertThat(body(get(ref, "/api/v1/chats")).get(0).get("lastMessage").get("deleted").asBoolean()).isTrue();

        // typing reaches only the other party, and only from someone in the chat
        chatService.typing(Actor.candidate(candId), req);
        verify(ws).convertAndSendToUser(eq(String.valueOf(refId)), eq("/queue/chat-typing"), any());
        chatService.typing(Actor.candidate(refId + 999), req);
        verify(ws, times(1)).convertAndSendToUser(anyString(), eq("/queue/chat-typing"), any());

        // m1 belongs to the referrer; a stranger can't touch it
        String other = candidate("other@chat.test");
        delete(other, chat + "/" + m1).andExpect(status().isNotFound());
    }

    // ------------------------------------------------------------------ helpers

    private List<JsonNode> chatNotifications(String token) throws Exception {
        List<JsonNode> out = new java.util.ArrayList<>();
        for (JsonNode n : body(get(token, "/api/v1/notifications"))) {
            if (n.get("type").asText().equals("NEW_CHAT_MESSAGE")) out.add(n);
        }
        return out;
    }

    private static JsonNode last(JsonNode arr) { return arr.get(arr.size() - 1); }

    private static JsonNode byId(JsonNode arr, long id) {
        for (JsonNode n : arr) if (n.get("id").asLong() == id) return n;
        throw new AssertionError("no message " + id);
    }

    /** Empty fields are left out of the JSON. */
    private static boolean absent(JsonNode n, String field) { return n.get(field) == null || n.get(field).isNull(); }

    private String verifiedReferrer(String admin, String email, String company) throws Exception {
        String t = token(post(null, "/api/v1/auth/register", Map.of("username", email.replace("@", "_"), "password", "password123", "role", "REFERRER",
                "fullName", "Ref " + email, "linkedinUrl", "linkedin.com/in/" + email.replace("@", "-").replace(".", "-"))));
        post(t, "/api/v1/referrer/verification", Map.of("companyName", company, "roleTitle", "Engineer")).andExpect(status().isCreated());
        for (JsonNode v : body(get(admin, "/api/v1/admin/verifications"))) {
            if (v.get("username").asText().equals(email.replace("@", "_"))) {
                post(admin, "/api/v1/admin/verifications/" + v.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());
            }
        }
        put(t, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "payoutMode", "PLATFORM", "nickname", nick()))
                .andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));
        return t;
    }

    private String candidate(String email) throws Exception {
        String t = token(post(null, "/api/v1/auth/register", Map.of("username", email.replace("@", "_"), "password", "password123", "role", "CANDIDATE",
                "fullName", "Cand " + email, "linkedinUrl", "linkedin.com/in/" + email.replace("@", "-").replace(".", "-"))));
        post(t, "/api/v1/candidate/cvs", Map.of("label", "Backend", "url", "https://drive.google.com/file/d/test-cv/view")).andExpect(status().isCreated());
        return t;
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

    private ResultActions patch(String token, String url, Object body) throws Exception {
        return mvc.perform(auth(MockMvcRequestBuilders.patch(url), token).contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body)));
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

    private static final java.util.concurrent.atomic.AtomicInteger NICK = new java.util.concurrent.atomic.AtomicInteger();

    private static String nick() { return "Test Nick " + NICK.incrementAndGet() + " " + System.nanoTime() % 100000; }
}
