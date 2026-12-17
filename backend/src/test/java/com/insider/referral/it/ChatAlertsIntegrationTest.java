package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.event.ApplicationEvents;
import org.springframework.test.context.event.RecordApplicationEvents;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.notification.NotificationRepository;
import com.insider.referral.notification.NotificationService.NotificationCreated;
import com.insider.referral.notification.NotificationService.UnreadChanged;
import com.insider.referral.notification.NotificationTexts;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.request.ReferralRequest;
import com.insider.referral.request.ReferralRequestRepository;

/**
 * Phone alerts for chat. A referrer hears once: while any job seeker's message is still unread, more messages (from
 * the same or other job seekers) only update the lists, and they share one entry in the phone's notification list.
 * The job seeker hears about every message from the referrer; several within a minute buzz once. Nobody is alerted
 * about their own message, and reading updates the number on the app icon.
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true",
        "app.admin.username=admin_ca_test.local",
        "app.admin.password=admin-pass-123",
        "app.jobs.status-check-delay=PT1000H"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
@RecordApplicationEvents
class ChatAlertsIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired ReferralRequestRepository requests;
    @Autowired NotificationRepository notificationRepo;
    @Autowired ApplicationEvents events;

    String admin, referrer;

    @Test
    void referrerHearsOnceUntilTheyOpenTheChatsAndTheSeekerHearsEveryMessage() throws Exception {
        admin = login("admin_ca_test.local", "admin-pass-123");
        referrer = verifiedReferrer(admin, "ca_ref_test.local", "Chat Corp", "PLATFORM");
        long refId = me(referrer);
        String a = candidate("ca_seeker_a"), b = candidate("ca_seeker_b");
        long aId = me(a), bId = me(b);
        long reqA = referredRequest(a, "https://jobs.chatcorp.test/a", 300);
        long reqB = referredRequest(b, "https://jobs.chatcorp.test/b", 300);
        post(referrer, "/api/v1/notifications/read-all", Map.of()); // the new-request alerts: seen

        // ---- the referrer writes to job seeker A: A is alerted, the referrer (who wrote it) isn't
        events.clear();
        send(referrer, reqA, "Hi, I referred you");
        NotificationCreated e = onlyChatAlert(aId);
        assertThat(e.repeat()).isFalse();
        assertThat(e.payload()).containsEntry("variant", "SEEKER").containsEntry("opportunityTitle", "Backend Engineer")
                .containsEntry("company", "Chat Corp").doesNotContainKey("collapse");
        assertThat(NotificationTexts.title(e.type(), e.payload())).isEqualTo("New message from your referrer");
        assertThat(NotificationTexts.body(e.type(), e.payload())).isEqualTo("Your referrer sent you a message about Backend Engineer at Chat Corp.");
        assertThat(chatAlerts(refId)).isEmpty();

        // ---- a second message within the minute: the list updates, no second buzz
        events.clear();
        send(referrer, reqA, "Send me the application number");
        assertThat(onlyChatAlert(aId).repeat()).isTrue();

        // ---- a minute later, still unread: every message from the referrer buzzes again, "3 new messages"
        backdateChatAlert(aId, reqA, Duration.ofMinutes(2));
        events.clear();
        send(referrer, reqA, "Any news?");
        e = onlyChatAlert(aId);
        assertThat(e.repeat()).isFalse();
        assertThat(e.payload()).containsEntry("count", 3);
        assertThat(NotificationTexts.body(e.type(), e.payload())).isEqualTo("Your referrer sent you 3 new messages about Backend Engineer at Chat Corp.");

        // ---- the referrer opens job seeker B's chat too
        send(referrer, reqB, "Hello B");

        // ---- job seeker A replies: the referrer hears about it (one shared entry for all their chats)
        events.clear();
        send(a, reqA, "Thanks! Here it is: 123");
        e = onlyChatAlert(refId);
        assertThat(e.repeat()).isFalse();
        assertThat(e.payload()).containsEntry("variant", "REFERRER").containsEntry("collapse", "chat-referrer");
        assertThat(NotificationTexts.body(e.type(), e.payload()))
                .isEqualTo("A job seeker sent you a message about Backend Engineer at Chat Corp. Open ProLink to reply.");
        assertThat(chatAlerts(aId)).isEmpty();

        // ---- job seeker B writes while A's message is still unread: no second buzz, the list still updates
        events.clear();
        send(b, reqB, "Hi, any update?");
        assertThat(onlyChatAlert(refId).repeat()).isTrue();
        // ---- and more from A, even much later: still quiet until the referrer opens the chats
        backdateChatAlert(refId, reqA, Duration.ofHours(5));
        events.clear();
        send(a, reqA, "Hello?");
        assertThat(onlyChatAlert(refId).repeat()).isTrue();
        assertThat(unreadAlerts(referrer)).isEqualTo(2); // the two conversations, still on the referrer's list

        // ---- the referrer reads A's chat (the icon number goes down); B's is still unread, so A's next one stays quiet
        events.clear();
        post(referrer, "/api/v1/requests/" + reqA + "/chat/read", Map.of()).andExpect(status().isOk());
        assertThat(events.stream(UnreadChanged.class).filter(u -> u.userId() == refId)).hasSize(1);
        events.clear();
        send(a, reqA, "One more thing");
        assertThat(onlyChatAlert(refId).repeat()).isTrue();

        // ---- the referrer reads both: the next message buzzes again
        post(referrer, "/api/v1/requests/" + reqA + "/chat/read", Map.of()).andExpect(status().isOk());
        post(referrer, "/api/v1/requests/" + reqB + "/chat/read", Map.of()).andExpect(status().isOk());
        assertThat(unreadAlerts(referrer)).isZero();
        events.clear();
        send(b, reqB, "Did you get my CV?");
        e = onlyChatAlert(refId);
        assertThat(e.repeat()).isFalse();
        assertThat(e.payload()).containsEntry("variant", "REFERRER");

        // ---- reading everything also updates the icon number; reading again when nothing is unread sends nothing
        events.clear();
        post(a, "/api/v1/notifications/read-all", Map.of());
        post(a, "/api/v1/notifications/read-all", Map.of());
        assertThat(events.stream(UnreadChanged.class).filter(u -> u.userId() == aId)).hasSize(1);
        assertThat(bId).isNotEqualTo(aId);
    }

    @Test
    void statusChangesAlertTheOtherSideOnly() throws Exception {
        admin = login("admin_ca_test.local", "admin-pass-123");
        referrer = verifiedReferrer(admin, "ca_ref2_test.local", "Status Chat Corp", "PLATFORM");
        long refId = me(referrer);
        String cand = candidate("ca_seeker_c");
        long candId = me(cand);
        events.clear();
        long req = body(post(cand, "/api/v1/requests", Map.of("offerId", offer("https://jobs.statuschat.test/1", 300), "cvId", cv(cand)))
                .andExpect(status().isCreated())).get("id").asLong();
        assertThat(alerts(refId)).extracting(NotificationCreated::type).containsExactly(NotificationType.NEW_REQUEST);
        assertThat(alerts(candId)).isEmpty();

        events.clear();
        post(referrer, "/api/v1/requests/" + req + "/accept", Map.of()).andExpect(status().isOk());
        assertThat(alerts(candId)).singleElement().satisfies(n -> {
            assertThat(n.type()).isEqualTo(NotificationType.REQUEST_STATUS_CHANGED);
            assertThat(n.repeat()).isFalse();
            assertThat(NotificationTexts.body(n.type(), n.payload()))
                    .isEqualTo("Backend Engineer at Status Chat Corp: Accepted. The referrer plans to refer the CV.");
        });
        assertThat(alerts(refId)).isEmpty();
    }

    private List<NotificationCreated> alerts(long userId) {
        return events.stream(NotificationCreated.class).filter(n -> n.userId() == userId).toList();
    }

    private List<NotificationCreated> chatAlerts(long userId) {
        return alerts(userId).stream().filter(n -> n.type() == NotificationType.NEW_CHAT_MESSAGE).toList();
    }

    private NotificationCreated onlyChatAlert(long userId) {
        List<NotificationCreated> list = chatAlerts(userId);
        assertThat(list).hasSize(1);
        return list.get(0);
    }

    private void send(String token, long req, String text) throws Exception {
        post(token, "/api/v1/requests/" + req + "/chat", Map.of("body", text)).andExpect(status().isCreated());
    }

    /** As if the last chat alert for this conversation was updated [ago] ago. */
    private void backdateChatAlert(long userId, long req, Duration ago) {
        notificationRepo.findFirstByUserIdAndGroupKeyAndReadAtIsNullOrderByIdDesc(userId, "chat:" + req).ifPresent(n -> {
            n.setCreatedAt(Instant.now().minus(ago));
            notificationRepo.save(n);
        });
    }

    private long unreadAlerts(String token) throws Exception {
        return body(get(token, "/api/v1/notifications/unread-count")).get("count").asLong();
    }

    private long me(String token) throws Exception {
        return body(get(token, "/api/v1/me")).get("id").asLong();
    }

    // ------------------------------------------------------------------ scenario helpers

    private void change(long id, Consumer<ReferralRequest> c) {
        ReferralRequest r = requests.findById(id).orElseThrow();
        c.accept(r);
        requests.save(r);
    }

    private String notifs(String token) throws Exception {
        return body(get(token, "/api/v1/notifications")).toString();
    }

    private void markAllRead(String token) throws Exception {
        post(token, "/api/v1/notifications/read-all", Map.of());
    }

    private final Map<String, Long> cvs = new HashMap<>();

    private String candidate(String name) throws Exception {
        String token = register("CANDIDATE", name + "_test.local", "Seeker " + name, "linkedin.com/in/" + name.replace('_', '-'));
        cvs.put(token, body(post(token, "/api/v1/candidate/cvs", Map.of("label", "CV",
                "url", "https://drive.google.com/file/d/" + name + "/view"))).get("id").asLong());
        return token;
    }

    private long cv(String token) { return cvs.get(token); }

    private long offer(String link, int price) throws Exception {
        long opp = body(post(referrer, "/api/v1/opportunities", opportunity(link, price)).andExpect(status().isCreated())).get("id").asLong();
        return body(get(null, "/api/v1/opportunities/" + opp + "/offers")).get(0).get("offerId").asLong();
    }

    private long referredRequest(String cand, String link, int price) throws Exception {
        long req = body(post(cand, "/api/v1/requests", Map.of("offerId", offer(link, price), "cvId", cv(cand)))
                .andExpect(status().isCreated())).get("id").asLong();
        post(referrer, "/api/v1/requests/" + req + "/accept", Map.of()).andExpect(status().isOk());
        post(referrer, "/api/v1/requests/" + req + "/referred", Map.of()).andExpect(jsonPath("$.status").value("REFERRED"));
        return req;
    }

    // ------------------------------------------------------------------ helpers

    private String verifiedReferrer(String admin, String username, String company, String payoutMode) throws Exception {
        String referrer = register("REFERRER", username, "Ref " + username, "https://www.linkedin.com/in/" + username.replace('.', '-') + "/");
        JsonNode v = body(post(referrer, "/api/v1/referrer/verification", Map.of("companyName", company, "roleTitle", "Engineer"))
                .andExpect(status().isCreated()));
        for (JsonNode q : body(get(admin, "/api/v1/admin/verifications"))) {
            if (username.equals(q.get("username").asText())) {
                post(admin, "/api/v1/admin/verifications/" + q.get("id").asLong() + "/approve", Map.of()).andExpect(status().isOk());
            }
        }
        put(referrer, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "payoutMode", payoutMode,
                "nickname", "Free Nick " + System.nanoTime() % 1000000)).andExpect(status().isOk())
                .andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));
        org.assertj.core.api.Assertions.assertThat(v.get("otp").asText()).matches("\\d{6}");
        return referrer;
    }

    private static Map<String, Object> opportunity(String link, Integer price) {
        Map<String, Object> m = new HashMap<>(Map.of("title", "Backend Engineer", "jobLink", link,
                "specialization", "backend-development", "seniority", "SENIOR", "location", "Cairo", "capacity", 5));
        if (price != null) m.put("price", price);
        return m;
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
