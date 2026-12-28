package com.insider.referral.notification;

import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Arabic push notifications, for phones whose app is in Arabic. Same wording as the app's own Arabic
 * (mobile/assets/i18n/ar.json); {@link NotificationTexts} has the English.
 * <p>Keys: the type, or TYPE.VARIANT when that variant (who it is for) has its own text. A count changes the Arabic
 * noun, so a key can also have #one, #two and #few (3-10) wordings; a missing one uses the plain text.
 * <p>Every text starts with an Arabic word: phones take the direction of the whole line from the first letter.
 */
final class ArabicNotificationTexts {
    private ArabicNotificationTexts() {}

    record Text(String title, String body) {}

    private static Text t(String title, String body) { return new Text(title, body); }

    static final Map<String, Text> TEXTS = Map.ofEntries(
            // ---- account
            Map.entry("ACCOUNT_APPROVED", t("تمت الموافقة على حسابك", "أهلًا بك! راجعنا حسابك ووافقنا عليه.")),
            Map.entry("ACCOUNT_APPROVED.CANDIDATE", t("تمت الموافقة على حسابك", "أهلًا بك! يمكنك الآن البحث عن الفرص وطلب مراجعة سيرتك الذاتية والترشيح من محترفين موثَّقين.")),
            Map.entry("ACCOUNT_APPROVED.REFERRER", t("تمت الموافقة على حسابك", "أهلًا بك! يمكنك الآن نشر الفرص وقبول الطلبات.")),
            Map.entry("ACCOUNT_APPROVED.REFERRER_VERIFY", t("تمت الموافقة على حسابك", "أهلًا بك! الخطوة التالية: وثّق شركتك برمز LinkedIn لتبدأ الترشيح.")),
            Map.entry("ACCOUNT_APPROVED.BOTH", t("تمت الموافقة على حسابك", "أهلًا بك! يمكنك الآن طلب الترشيحات وترشيح الآخرين.")),
            Map.entry("ACCOUNT_APPROVED.BOTH_VERIFY", t("تمت الموافقة على حسابك", "أهلًا بك! يمكنك طلب الترشيحات الآن. ولترشيح الآخرين، وثّق شركتك أولًا.")),
            Map.entry("ACCOUNT_REJECTED", t("حسابك يحتاج إلى تعديلات", "لم تتم الموافقة على حسابك: {reasonLabel}. {note} حدّث ملفك واطلب المراجعة من جديد.")),
            Map.entry("ACCOUNT_BLOCKED", t("تم حظر حسابك", "تم حظر حسابك. السبب: {reason}")),
            Map.entry("ACCOUNT_UNBLOCKED", t("عاد حسابك نشطًا", "يمكنك تسجيل الدخول واستخدام ProLink من جديد.")),
            Map.entry("VERIFICATION_APPROVED", t("تم توثيق ملفك", "يمكنك الآن نشر الفرص وقبول الطلبات.")),
            Map.entry("VERIFICATION_REJECTED", t("رُفض التوثيق", "رُفض توثيق ملفك: {reason}")),
            Map.entry("LINKEDIN_VERIFIED", t("تم توثيق LinkedIn", "تم توثيق ملفك على LinkedIn.")),
            Map.entry("LINKEDIN_REJECTED", t("لم يتم توثيق LinkedIn", "لم نتمكن من توثيق ملفك على LinkedIn: {reason}")),
            Map.entry("FEEDBACK_REPLY", t("رددنا على رسالتك", "رد فريقنا: {reply}")),

            // ---- jobs
            Map.entry("NEW_OPPORTUNITY_MATCH", t("فرصة جديدة لك", "فرصة جديدة: {title} في {company}")),
            Map.entry("NEW_OPPORTUNITY_MATCH.MANY", t("فرص جديدة لك", "لديك {count} فرصة جديدة تناسب ما تبحث عنه. أحدثها: {title} في {company}.")),
            Map.entry("NEW_OPPORTUNITY_MATCH.MANY#two", t("فرصتان جديدتان لك", "لديك فرصتان جديدتان تناسبان ما تبحث عنه. أحدثهما: {title} في {company}.")),
            Map.entry("NEW_OPPORTUNITY_MATCH.MANY#few", t("فرص جديدة لك", "لديك {count} فرص جديدة تناسب ما تبحث عنه. أحدثها: {title} في {company}.")),
            Map.entry("NEW_OPPORTUNITY_IN_COMPANY", t("فرصة جديدة في شركتك", "فرصة جديدة في {company}: {title}. هل تريد تقديم الاستشارة والترشيح لها؟ حدّد رسوم استشارتك.")),
            Map.entry("NEW_OPPORTUNITY_IN_COMPANY.MANY", t("فرص جديدة في شركتك", "نُشرت {count} فرصة جديدة في {company}. أحدثها: {title}. حدّد رسوم استشارتك لتقدّم ترشيحات.")),
            Map.entry("NEW_OPPORTUNITY_IN_COMPANY.MANY#two", t("فرصتان جديدتان في شركتك", "نُشرت فرصتان جديدتان في {company}. أحدثهما: {title}. حدّد رسوم استشارتك لتقدّم ترشيحات.")),
            Map.entry("NEW_OPPORTUNITY_IN_COMPANY.MANY#few", t("فرص جديدة في شركتك", "نُشرت {count} فرص جديدة في {company}. أحدثها: {title}. حدّد رسوم استشارتك لتقدّم ترشيحات.")),
            Map.entry("OPPORTUNITY_HANDED_OVER", t("أصبحت تدير منشورًا", "توقف ناشر {title} عن الترشيح عليها. يبقى المنشور، وأصبحت أنت من يديره.")),

            // ---- requests
            Map.entry("NEW_REQUEST", t("طلب ترشيح جديد", "طلب منك باحث عن عمل مراجعة سيرته الذاتية لوظيفة {opportunityTitle}.")),
            Map.entry("REQUEST_STATUS_CHANGED", t("تحديث الطلب", "بشأن {job}: {statusLine}")),
            Map.entry("REQUEST_EXPIRING_SOON", t("طلب على وشك الانتهاء", "تنتهي خلال 24 ساعة صلاحية الطلب بشأن {job}. يُرجى الرد.")),
            Map.entry("STILL_PLANNING_TO_REFER", t("هل ما زلت تنوي الترشيح؟", "يُغلق خلال {days} يومًا الطلب بشأن {job}. هل ما زلت تنوي ترشيح هذا الباحث عن عمل؟ امنح نفسك وقتًا إضافيًا أو أخبره بأنك لا تستطيع.")),
            Map.entry("STILL_PLANNING_TO_REFER#one", t("هل ما زلت تنوي الترشيح؟", "يُغلق خلال يوم واحد الطلب بشأن {job}. هل ما زلت تنوي ترشيح هذا الباحث عن عمل؟ امنح نفسك وقتًا إضافيًا أو أخبره بأنك لا تستطيع.")),
            Map.entry("STILL_PLANNING_TO_REFER#two", t("هل ما زلت تنوي الترشيح؟", "يُغلق خلال يومين الطلب بشأن {job}. هل ما زلت تنوي ترشيح هذا الباحث عن عمل؟ امنح نفسك وقتًا إضافيًا أو أخبره بأنك لا تستطيع.")),
            Map.entry("STILL_PLANNING_TO_REFER#few", t("هل ما زلت تنوي الترشيح؟", "يُغلق خلال {days} أيام الطلب بشأن {job}. هل ما زلت تنوي ترشيح هذا الباحث عن عمل؟ امنح نفسك وقتًا إضافيًا أو أخبره بأنك لا تستطيع.")),
            Map.entry("ANY_NEWS_FROM_HR", t("هل من أخبار من الموارد البشرية؟", "يُغلق خلال {days} يومًا دون مقابلة الطلب بشأن {job}. هل ما زلت تنتظر الموارد البشرية؟ امنحه وقتًا إضافيًا.")),
            Map.entry("ANY_NEWS_FROM_HR#one", t("هل من أخبار من الموارد البشرية؟", "يُغلق خلال يوم واحد دون مقابلة الطلب بشأن {job}. هل ما زلت تنتظر الموارد البشرية؟ امنحه وقتًا إضافيًا.")),
            Map.entry("ANY_NEWS_FROM_HR#two", t("هل من أخبار من الموارد البشرية؟", "يُغلق خلال يومين دون مقابلة الطلب بشأن {job}. هل ما زلت تنتظر الموارد البشرية؟ امنحه وقتًا إضافيًا.")),
            Map.entry("ANY_NEWS_FROM_HR#few", t("هل من أخبار من الموارد البشرية؟", "يُغلق خلال {days} أيام دون مقابلة الطلب بشأن {job}. هل ما زلت تنتظر الموارد البشرية؟ امنحه وقتًا إضافيًا.")),
            Map.entry("REFERRAL_TIME_EXTENDED", t("المحترف يحتاج إلى وقت إضافي", "ما زال المحترف ينوي ترشيحك بشأن {job} وطلب وقتًا إضافيًا.")),
            Map.entry("HR_WAIT_EXTENDED", t("ما زلنا في انتظار الموارد البشرية", "ما زال المحترف ينتظر رد الموارد البشرية بشأن {job} ومنح الطلب وقتًا إضافيًا.")),
            Map.entry("INTERVIEW_PREP", t("حصل من رشّحته على مقابلة", "حصل الباحث عن عمل الذي رشّحته على مقابلة بشأن {job}. يمكنه مراسلتك الآن: ساعده على الاستعداد.")),
            Map.entry("STATUS_CHECK", t("هل من أخبار من {company}؟", "هل حصلت على مقابلة لوظيفة {opportunityTitle}؟ اضغط لتخبرنا: مقابلة، أو ليس بعد، أو رفض.")),
            Map.entry("STATUS_CHECK_REMINDER", t("يُرجى الإجابة: هل من أخبار من {company}؟", "أخبرنا بما حدث في وظيفة {opportunityTitle}. إذا لم تُجب بحلول الغد، فلن تتمكن من إرسال طلبات جديدة حتى تجيب.")),
            Map.entry("INTERVIEW_CONFIRM_NEEDED", t("هل حصلت على مقابلة؟", "أفاد المحترف بأنك حصلت على مقابلة بشأن {job}. افتح الطلب وأخبرنا بما حدث. نقاطك موقوفة حتى تجيب.")),
            Map.entry("NEW_PROOF", t("إثبات جديد", "تمت إضافة إثبات جديد إلى الطلب بشأن {job}.")),
            Map.entry("REPORT_OPENED", t("تم فتح بلاغ", "تم فتح بلاغ بشأن {job}. سيراجعه فريقنا وقد يتواصل معك.")),
            Map.entry("REPORT_OUTCOME", t("تم حل البلاغ", "تم حل بلاغ بشأن {job}.")),

            // ---- chat
            Map.entry("NEW_CHAT_MESSAGE", t("رسالة جديدة", "رسائل جديدة ({count}) بشأن {job}.")),
            Map.entry("NEW_CHAT_MESSAGE.REFERRER", t("رسالة جديدة", "راسلك باحث عن عمل بشأن {job}. افتح ProLink للرد.")),
            Map.entry("NEW_CHAT_MESSAGE.SEEKER", t("رسائل جديدة من المحترف", "أرسل إليك المحترف {count} رسالة جديدة بشأن {job}.")),
            Map.entry("NEW_CHAT_MESSAGE.SEEKER#one", t("رسالة جديدة من المحترف", "أرسل إليك المحترف رسالة بشأن {job}.")),
            Map.entry("NEW_CHAT_MESSAGE.SEEKER#two", t("رسالتان جديدتان من المحترف", "أرسل إليك المحترف رسالتين جديدتين بشأن {job}.")),
            Map.entry("NEW_CHAT_MESSAGE.SEEKER#few", t("رسائل جديدة من المحترف", "أرسل إليك المحترف {count} رسائل جديدة بشأن {job}.")),
            Map.entry("NEW_CHAT_MESSAGE.PLATFORM", t("رسائل من ProLink", "أرسل فريق ProLink {count} رسالة بشأن {job}.")),
            Map.entry("NEW_CHAT_MESSAGE.PLATFORM#one", t("رسالة من ProLink", "أرسل فريق ProLink رسالة بشأن {job}.")),
            Map.entry("NEW_CHAT_MESSAGE.PLATFORM#two", t("رسالتان من ProLink", "أرسل فريق ProLink رسالتين بشأن {job}.")),
            Map.entry("NEW_CHAT_MESSAGE.PLATFORM#few", t("رسائل من ProLink", "أرسل فريق ProLink {count} رسائل بشأن {job}.")),

            // ---- money
            Map.entry("PAYMENT_DUE", t("رسوم الاستشارة مستحقة", "مبارك اختيارك لإجراء مقابلة! رسوم الاستشارة البالغة {amount} ج.م مستحقة بشأن {job}. نقاطك موقوفة حتى تدفعها وترفق الإثبات.")),
            Map.entry("PAYMENT_REMINDER", t("تذكير برسوم الاستشارة", "ما زالت رسوم الاستشارة البالغة {amount} ج.م مستحقة بشأن {job}.")),
            Map.entry("PAYMENT_MARKED_PAID", t("تم إرسال رسوم الاستشارة", "أفاد الباحث عن عمل بأنه أرسل رسوم الاستشارة البالغة {amount} ج.م بشأن {job}. يُرجى التحقق والتأكيد.")),
            Map.entry("PAYMENT_CONFIRMED", t("تم تأكيد رسوم الاستشارة", "تم تأكيد رسوم الاستشارة بشأن {job}. شكرًا لك!")),
            Map.entry("PAYOUT_SENT", t("تم إرسال نصيبك", "تم إرسال {amount} ج.م إليك (الرقم المرجعي {reference}).")),
            Map.entry("COMMISSION_DUE", t("عمولة مستحقة", "عمولة المنصة البالغة {amount} ج.م مستحقة. أرسلها إلى حساب InstaPay الخاص بـ ProLink الظاهر في صفحة العمولات، ثم ارفع الإثبات لتواصل نشر الفرص.")),
            Map.entry("COMMISSION_OVERDUE", t("عمولة متأخرة", "عمولتك البالغة {amount} ج.م متأخرة. لا يمكنك قبول طلبات جديدة حتى تدفعها.")),
            Map.entry("COMMISSION_CONFIRMED", t("تم تأكيد العمولة", "استلمنا عمولتك البالغة {amount} ج.م. شكرًا لك!")),
            Map.entry("COMMISSION_PROOF_REJECTED", t("لم يُقبل إثبات العمولة", "لم نتمكن من قبول إثبات العمولة البالغة {amount} ج.م: {reason}. ارفع إثباتًا جديدًا لتنشر الوظائف من جديد.")),

            // ---- admins
            Map.entry("ADMIN_ACCOUNT_TO_REVIEW", t("حسابات للمراجعة", "حسابات في انتظار المراجعة: {count}. أحدثها: {name}.")),
            Map.entry("ADMIN_VERIFICATION_TO_REVIEW", t("عمليات تحقق LinkedIn للمراجعة", "عمليات تحقق LinkedIn المنتظرة: {count}. أحدثها: {name} ({company}).")),
            Map.entry("ADMIN_NEW_REPORT", t("بلاغات جديدة", "بلاغات مفتوحة للمراجعة: {count}. أحدثها على الطلب رقم {requestId}.")),
            Map.entry("ADMIN_NEW_FEEDBACK", t("ملاحظات جديدة", "مشكلات واقتراحات للقراءة: {count}.")),
            Map.entry("ADMIN_PAYMENT_TO_CONFIRM", t("مدفوعات للتأكيد", "مدفوعات للتأكيد على حساب المنصة: {count}. أحدثها: {amount} ج.م للطلب رقم {requestId}.")),
            Map.entry("ADMIN_COMMISSION_TO_CONFIRM", t("عمولات للتأكيد", "إثباتات عمولة للتحقق: {count}. أحدثها: {amount} ج.م للطلب رقم {requestId}.")),
            Map.entry("ADMIN_SKILL_TO_REVIEW", t("مهارات جديدة للمراجعة", "مهارات جديدة أضافها المستخدمون: {count}. أحدثها: {name}. وافق عليها أو ادمجها مع مهارة موجودة أو احذفها.")));

    /** What a status change means, in a sentence. TO.FROM when it depends on where the request was. */
    static final Map<String, String> STATUS_LINE = Map.ofEntries(
            Map.entry("REQUESTED", "تم إرسال الطلب."),
            Map.entry("UNDER_REVIEW", "يراجع المحترف السيرة الذاتية."),
            Map.entry("ACCEPTED", "قبل المحترف الطلب وينوي ترشيح السيرة الذاتية."),
            Map.entry("REFERRED", "تم إرسال السيرة الذاتية إلى الموارد البشرية."),
            Map.entry("INTERVIEW_SCHEDULED", "تأكدت المقابلة. بالتوفيق!"),
            Map.entry("PAID", "تم دفع رسوم الاستشارة."),
            Map.entry("COMPLETED", "اكتمل هذا الترشيح."),
            Map.entry("REJECTED", "رأى المحترف أن السيرة الذاتية غير مناسبة للوظيفة."),
            Map.entry("EXPIRED", "انتهى الوقت قبل الخطوة التالية."),
            Map.entry("EXPIRED.REQUESTED", "لم يرد المحترف في الوقت المحدد."),
            Map.entry("EXPIRED.UNDER_REVIEW", "لم يرد المحترف في الوقت المحدد."),
            Map.entry("EXPIRED.ACCEPTED", "لم تُرشَّح السيرة الذاتية في الوقت المحدد."),
            Map.entry("CLOSED_BY_REFERRER", "أغلق المحترف هذا الطلب."),
            Map.entry("OPPORTUNITY_DELETED", "حُذف منشور الوظيفة، لذا أُغلق هذا الطلب."),
            Map.entry("NOT_SELECTED", "لم يتم الاختيار هذه المرة."),
            Map.entry("CANCELLED", "تم إلغاء هذا الطلب."));

    static final Map<String, String> REJECT_REASON = Map.of(
            "NAME_MISMATCH", "اسمك لا يطابق ملفك على LinkedIn",
            "COMPANY_MISMATCH", "شركتك لا تطابق ملفك على LinkedIn",
            "PHOTO_MISMATCH", "صورتك لا تطابق ملفك على LinkedIn",
            "LINKEDIN_INVALID", "لم نتمكن من تأكيد ملفك على LinkedIn",
            "NICKNAME_INAPPROPRIATE", "اسمك المستعار غير لائق",
            "NICK_PHOTO_INAPPROPRIATE", "صورة اسمك المستعار غير لائقة",
            "FAKE_ACCOUNT", "لا يبدو الحساب حقيقيًا",
            "OTHER", "راجع الملاحظة");

    private static final Pattern PLACEHOLDER = Pattern.compile("\\{(\\w+)}");

    static String title(NotificationType type, Map<String, Object> payload) { return fill(text(type, payload).title(), payload); }

    static String body(NotificationType type, Map<String, Object> payload) { return fill(text(type, payload).body(), payload); }

    private static Text text(NotificationType type, Map<String, Object> payload) {
        String key = type.name() + "." + payload.get("variant");
        if (!TEXTS.containsKey(key)) key = type.name();
        Object n = payload.containsKey("days") ? payload.get("days") : payload.get("count");
        Text counted = TEXTS.get(key + "#" + form(n instanceof Number x ? x.longValue() : 1));
        return counted != null ? counted : TEXTS.getOrDefault(key, new Text("تحديث", ""));
    }

    private static String form(long n) {
        if (n == 1) return "one";
        if (n == 2) return "two";
        return n % 100 >= 3 && n % 100 <= 10 ? "few" : "many";
    }

    private static String fill(String template, Map<String, Object> payload) {
        Matcher m = PLACEHOLDER.matcher(template);
        StringBuilder sb = new StringBuilder();
        while (m.find()) {
            String value = switch (m.group(1)) {
                case "job" -> job(payload);
                case "statusLine" -> statusLine(payload);
                case "reasonLabel" -> {
                    String reason = String.valueOf(payload.get("reason"));
                    yield REJECT_REASON.getOrDefault(reason, isolate(reason));
                }
                default -> isolate(payload.get(m.group(1)));
            };
            // no gap where a value is missing (an account review without a note)
            if (value.isEmpty() && m.end() < template.length() && template.charAt(m.end()) == ' '
                    && m.start() > 0 && template.charAt(m.start() - 1) == ' ') {
                m.appendReplacement(sb, "");
                sb.setLength(sb.length() - 1);
            } else {
                m.appendReplacement(sb, Matcher.quoteReplacement(value));
            }
        }
        return m.appendTail(sb).toString();
    }

    /** "وظيفة Backend Engineer في Vodafone", or "الطلب رقم 5" when the job isn't known. */
    private static String job(Map<String, Object> payload) {
        Object title = payload.get("opportunityTitle"), company = payload.get("company");
        if (title == null) return "الطلب رقم " + isolate(payload.get("requestId"));
        return "وظيفة " + isolate(title) + (company == null ? "" : " في " + isolate(company));
    }

    private static String statusLine(Map<String, Object> payload) {
        String to = String.valueOf(payload.get("to"));
        String specific = STATUS_LINE.get(to + "." + payload.get("from"));
        return specific != null ? specific : STATUS_LINE.getOrDefault(to, "تغيّرت حالة الطلب.");
    }

    /** Text people typed is often English: kept together (Unicode isolate) so it doesn't jump around in the Arabic line. */
    private static String isolate(Object value) {
        if (value == null || value.toString().isEmpty()) return "";
        return value instanceof Number ? value.toString() : "\u2068" + value + "\u2069";
    }
}
