package com.insider.referral.it;

import static org.mockito.ArgumentMatchers.anyMap;
import static org.mockito.ArgumentMatchers.contains;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.HashMap;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.notification.PushSender;

/** (Request numbers no other test in the shared database reaches: a real one would add its job to the text.)
 * Each phone gets its push notifications in the language its app is in; older app versions don't say and get English. */
@SpringBootTest(properties = "app.accounts.auto-approve=true")
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class PushLanguageIntegrationTest {
    static final String AR = "تم تأكيد الرسوم", EN = "Fee confirmed";

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired NotificationService notifications;
    @MockBean PushSender push;

    @Test
    void eachPhoneInItsOwnLanguage() throws Exception {
        JsonNode reg = json.readTree(post(null, "/api/v1/auth/register", Map.of("username", "push_lang_test.local", "password", "password123",
                "role", "CANDIDATE", "fullName", "Push Lang", "linkedinUrl", "linkedin.com/in/push-lang")).andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString());
        String token = reg.get("accessToken").asText();
        long user = reg.get("user").get("id").asLong();
        device(token, "pl-arabic", "ar");
        device(token, "pl-english", "en");
        device(token, "pl-old-app", null);

        notifications.notify(user, NotificationType.PAYMENT_CONFIRMED, Map.of("requestId", 900000005));
        sent("pl-arabic", AR);
        sent("pl-english", EN);
        sent("pl-old-app", EN);

        // the person switches the language in Settings, and the old app is updated
        clearInvocations(push);
        device(token, "pl-english", "ar");
        device(token, "pl-arabic", "en");
        device(token, "pl-old-app", "ar");
        notifications.notify(user, NotificationType.PAYMENT_CONFIRMED, Map.of("requestId", 900000006));
        sent("pl-english", AR);
        sent("pl-arabic", EN);
        sent("pl-old-app", AR);
    }

    private void sent(String device, String title) {
        verify(push, timeout(5000)).send(eq(device), eq(title), contains(title.equals(AR) ? "بشأن الطلب رقم" : "request #"), anyMap());
    }

    private void device(String token, String device, String lang) throws Exception {
        Map<String, Object> m = new HashMap<>(Map.of("token", device, "platform", "ANDROID"));
        if (lang != null) m.put("lang", lang);
        post(token, "/api/v1/devices", m).andExpect(status().isNoContent());
    }

    private ResultActions post(String token, String url, Object body) throws Exception {
        var b = MockMvcRequestBuilders.post(url).contentType(MediaType.APPLICATION_JSON).content(json.writeValueAsBytes(body));
        return mvc.perform(token == null ? b : b.header("Authorization", "Bearer " + token));
    }
}
