package com.insider.referral.notification;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.junit.jupiter.api.Test;

import com.insider.referral.notification.DeviceToken.Lang;
import com.insider.referral.request.RequestStatus;

class ArabicNotificationTextsTest {
    static final List<String> VARIANTS = List.of("", "MANY", "REFERRER", "SEEKER", "PLATFORM", "CANDIDATE", "REFERRER_VERIFY", "BOTH", "BOTH_VERIFY");

    /** Values nothing else in the texts contains, so a lost one is noticed. */
    static Map<String, Object> payload(String variant, int n) {
        Map<String, Object> p = new HashMap<>(Map.of("opportunityTitle", "JOBX", "company", "COMPANYX", "title", "TITLEX", "name", "NAMEX",
                "amount", 7531, "reference", "REFX", "reason", "REASONX", "reply", "REPLYX", "requestId", 8642));
        p.putAll(Map.of("count", n, "days", n, "note", "NOTEX", "to", "REFERRED"));
        if (!variant.isEmpty()) p.put("variant", variant);
        return p;
    }

    static String ar(NotificationType t, Map<String, Object> p) {
        return NotificationTexts.title(t, p, Lang.AR) + "\n" + NotificationTexts.body(t, p, Lang.AR);
    }

    static Set<String> values(String text) {
        Set<String> found = new HashSet<>();
        Matcher m = Pattern.compile("[A-Z]{3,}X\\b|7531|8642").matcher(text);
        while (m.find()) found.add(m.group());
        return found;
    }

    @Test
    void everyTypeAndVariantIsInArabicWithTheSameValuesAsTheEnglish() {
        for (NotificationType t : NotificationType.values()) {
            for (String v : VARIANTS) {
                for (int n : new int[] {1, 2, 5, 11}) {
                    Map<String, Object> p = payload(v, n);
                    String text = ar(t, p), as = t + " " + v + " " + n;
                    assertThat(text).as(as).doesNotContain("{").doesNotContain("null").doesNotContain("  ");
                    // the phone takes the direction from the first letter
                    assertThat(text.split("\n")).as(as).hasSize(2).allMatch(l -> l.matches("^[\u0621-\u064A].*"));
                    // English only inside the isolated values, and brand names
                    assertThat(text.replaceAll("\u2068[^\u2069]*\u2069", "").replaceAll("ProLink|LinkedIn|InstaPay", ""))
                            .as(as).doesNotContainPattern("[A-Za-z]");
                    String en = NotificationTexts.title(t, p, Lang.EN) + "\n" + NotificationTexts.body(t, p, Lang.EN);
                    assertThat(values(text)).as(as).containsAll(values(en));
                }
            }
        }
    }

    @Test
    void everyStatusAndRejectReasonHasArabic() {
        for (RequestStatus s : RequestStatus.values()) assertThat(ArabicNotificationTexts.STATUS_LINE).containsKey(s.name());
        for (var r : com.insider.referral.user.AccountRejectReason.values()) assertThat(ArabicNotificationTexts.REJECT_REASON).containsKey(r.name());
    }

    @Test
    void namesTheJobAndCompanyKeptTogether() {
        Map<String, Object> p = Map.of("requestId", 5, "from", "REQUESTED", "to", "EXPIRED", "opportunityTitle", "Backend Engineer", "company", "Vodafone");
        assertThat(NotificationTexts.body(NotificationType.REQUEST_STATUS_CHANGED, p, Lang.AR))
                .isEqualTo("بشأن وظيفة \u2068Backend Engineer\u2069 في \u2068Vodafone\u2069: لم يرد المحترف في الوقت المحدد.");
        assertThat(NotificationTexts.body(NotificationType.REQUEST_STATUS_CHANGED, Map.of("requestId", 5, "to", "REFERRED"), Lang.AR))
                .isEqualTo("بشأن الطلب رقم 5: تم إرسال السيرة الذاتية إلى الموارد البشرية.");
    }

    @Test
    void countsUseTheRightArabicNoun() {
        assertThat(seeker(1)).contains("رسالة بشأن");
        assertThat(seeker(2)).contains("رسالتين جديدتين");
        assertThat(seeker(3)).contains("3 رسائل جديدة");
        assertThat(seeker(11)).contains("11 رسالة جديدة");
        assertThat(seeker(103)).contains("103 رسائل جديدة");
        assertThat(NotificationTexts.body(NotificationType.STILL_PLANNING_TO_REFER, Map.of("days", 2, "requestId", 1), Lang.AR)).contains("خلال يومين");
    }

    private static String seeker(int n) {
        return NotificationTexts.body(NotificationType.NEW_CHAT_MESSAGE, Map.of("variant", "SEEKER", "count", n, "requestId", 1), Lang.AR);
    }

    @Test
    void aReviewWithoutANoteLeavesNoGap() {
        assertThat(NotificationTexts.body(NotificationType.ACCOUNT_REJECTED, Map.of("reason", "FAKE_ACCOUNT", "note", ""), Lang.AR))
                .isEqualTo("لم تتم الموافقة على حسابك: لا يبدو الحساب حقيقيًا. حدّث ملفك واطلب المراجعة من جديد.");
    }
}
