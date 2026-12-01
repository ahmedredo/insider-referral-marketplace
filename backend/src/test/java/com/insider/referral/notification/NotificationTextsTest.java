package com.insider.referral.notification;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.Map;

import org.junit.jupiter.api.Test;

class NotificationTextsTest {

    @Test
    void everyTypeHasText() {
        for (NotificationType t : NotificationType.values()) {
            assertThat(NotificationTexts.title(t)).as(t.name()).isNotBlank().isNotEqualTo("Update");
            assertThat(NotificationTexts.body(t, Map.of())).as(t.name()).isNotBlank();
        }
    }

    @Test
    void fillsPlaceholdersAndStatusLabels() {
        Map<String, Object> p = Map.of("requestId", 42, "to", "REFERRED");
        assertThat(NotificationTexts.body(NotificationType.REQUEST_STATUS_CHANGED, p)).isEqualTo("Request #42 is now: Referred to HR");
        assertThat(NotificationTexts.body(NotificationType.PAYMENT_DUE, Map.of("amount", 250, "requestId", 7)))
                .contains("250 EGP").contains("#7");
    }

    @Test
    void emailIsEnglishAndEscapesUserText() {
        String html = EmailTemplates.html(NotificationType.VERIFICATION_REJECTED, Map.of("reason", "<script>x</script>"),
                "https://app.test/referrer/verification");
        assertThat(html).contains("lang=\"en\"").contains("https://app.test/referrer/verification")
                .doesNotContain("<script>").contains("&lt;script&gt;").doesNotContain("rtl");
        assertThat(html).doesNotContainPattern("[\u0600-\u06FF]");
    }
}
