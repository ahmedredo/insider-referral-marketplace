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
        assertThat(NotificationTexts.body(NotificationType.REQUEST_STATUS_CHANGED, p)).isEqualTo("Request #42: The CV was referred to HR.");
        assertThat(NotificationTexts.body(NotificationType.PAYMENT_DUE, Map.of("amount", 250, "requestId", 7)))
                .contains("250 EGP").contains("request #7");
    }

    @Test
    void requestAlertsNameTheJobAndCompany() {
        Map<String, Object> p = Map.of("requestId", 5, "from", "REQUESTED", "to", "EXPIRED",
                "opportunityTitle", "Backend Engineer", "company", "Vodafone");
        assertThat(NotificationTexts.body(NotificationType.REQUEST_STATUS_CHANGED, p))
                .isEqualTo("Backend Engineer at Vodafone: Expired. The referrer didn't answer in time.");
        Map<String, Object> afterAccept = Map.of("requestId", 5, "from", "ACCEPTED", "to", "EXPIRED", "opportunityTitle", "QA", "company", "Valeo");
        assertThat(NotificationTexts.body(NotificationType.REQUEST_STATUS_CHANGED, afterAccept)).contains("wasn't referred in time");
        assertThat(NotificationTexts.body(NotificationType.PAYMENT_CONFIRMED, p))
                .isEqualTo("The consultation fee for Backend Engineer at Vodafone is confirmed. Thank you!");
        // titles are filled too (the weekly question names the company)
        assertThat(NotificationTexts.title(NotificationType.STATUS_CHECK, p)).isEqualTo("Any news from Vodafone?");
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
