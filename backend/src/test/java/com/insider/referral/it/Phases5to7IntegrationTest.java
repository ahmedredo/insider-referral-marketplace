package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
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
import com.insider.referral.payment.PaymentService;

/**
 * Phases 5-7 end-to-end over HTTP on real PostgreSQL: chat + masking + attachments, proofs,
 * Direct and Via-platform payments, commission dues (and the accept block when overdue),
 * reports + admin resolution, blocking (blacklist, refunds, login refused).
 */
@SpringBootTest(properties = {"app.accounts.auto-approve=true",
        "app.admin.username=admin_test.local",
        "app.admin.password=admin-pass-123",
        "app.jobs.expiry-delay=PT1H",
        "app.jobs.interview-confirm-delay=PT1H"
})
@AutoConfigureMockMvc
@Import(TestDatabase.class)
class Phases5to7IntegrationTest {
    private static final AtomicInteger SEQ = new AtomicInteger(500);

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired PaymentService paymentService;
    @MockBean StorageService storage;

    record User(String token, String username, String linkedin) {}

    @Test
    void chatPaymentsReportsBlocking() throws Exception {
        when(storage.presignedGetUrl(anyString(), any())).thenReturn("https://files.local/signed");
        String admin = login("admin_test.local", "admin-pass-123");

        // Two referrers at one company: Direct payout and Via-platform payout.
        User direct = verifiedReferrer(admin, "Globex", "DIRECT", "01099990001");
        User platform = verifiedReferrer(admin, "Globex", "PLATFORM", null);
        User cand = candidate();

        long opp = body(post(direct.token, "/api/v1/opportunities", Map.of("title", "Data Engineer", "specialization", "data-engineering",
                "jobLink", "https://globex.test/jobs/" + SEQ.incrementAndGet(), "price", 300, "capacity", 3))).get("id").asLong();
        long offerDirect = offerOf(opp, 0);
        post(platform.token, "/api/v1/opportunities/" + opp + "/offers", Map.of("price", 200, "capacity", 3)).andExpect(status().isCreated());

        // ------------------------------------------------ phase 5: chat + proofs
        long req = body(post(cand.token, "/api/v1/requests", Map.of("offerId", offerDirect))).get("id").asLong();
        post(cand.token, "/api/v1/requests/" + req + "/chat", Map.of("body", "hi"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("CHAT_CLOSED"));   // not opened yet
        // the referrer opens it to review: both can talk before any decision
        post(direct.token, "/api/v1/requests/" + req + "/open", Map.of()).andExpect(jsonPath("$.status").value("UNDER_REVIEW"))
                .andExpect(jsonPath("$.chatStartedAt").doesNotExist());
        // the referrer writes first; until then the job seeker can read the chat but not write
        get(cand.token, "/api/v1/requests/" + req + "/chat").andExpect(status().isOk());
        post(cand.token, "/api/v1/requests/" + req + "/chat", Map.of("body", "hi"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("CHAT_WAITING_FOR_REFERRER"));
        post(direct.token, "/api/v1/requests/" + req + "/chat", Map.of("body", "You should apply on the company site first"))
                .andExpect(status().isCreated());
        get(cand.token, "/api/v1/requests/" + req).andExpect(jsonPath("$.chatStartedAt").exists());
        post(cand.token, "/api/v1/requests/" + req + "/chat", Map.of("body", "Ok, applying now"))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.senderRole").value("CANDIDATE"));
        post(direct.token, "/api/v1/requests/" + req + "/accept", Map.of()).andExpect(status().isOk());

        post(direct.token, "/api/v1/requests/" + req + "/chat", Map.of("body", "Apply on the site first, then tell me"))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.senderRole").value("REFERRER"))
                .andExpect(jsonPath("$.mine").value(true));
        post(cand.token, "/api/v1/requests/" + req + "/chat", Map.of("body", "Done! call me 010 1234 5678 or omar@x.com"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.body").value("Done! call me [hidden] or [hidden]"));
        long attach = upload(cand.token, "CHAT_ATTACHMENT", "png");
        post(cand.token, "/api/v1/requests/" + req + "/chat", Map.of("attachmentFileId", attach)).andExpect(status().isCreated());

        JsonNode chat = body(get(direct.token, "/api/v1/requests/" + req + "/chat"));
        assertThat(chat).hasSize(5);
        assertThat(chat.get(0).get("body").asText()).isEqualTo("You should apply on the company site first");
        assertThat(chat.get(3).get("mine").asBoolean()).isFalse();
        assertThat(chat.get(3).get("body").asText()).isEqualTo("Done! call me [hidden] or [hidden]");   // stored masked
        assertThat(chat.toString()).doesNotContain("omar@x.com").doesNotContain("senderId");
        get(direct.token, "/api/v1/files/" + attach + "/download-url").andExpect(status().isOk());   // other party may open it
        get(platform.token, "/api/v1/files/" + attach + "/download-url").andExpect(status().isForbidden());
        get(platform.token, "/api/v1/requests/" + req + "/chat").andExpect(status().isNotFound());

        long referralProof = upload(direct.token, "PROOF", "png");
        post(direct.token, "/api/v1/requests/" + req + "/referred", Map.of("proofFileId", referralProof))
                .andExpect(jsonPath("$.status").value("REFERRED"));
        long atsEmail = upload(cand.token, "PROOF", "pdf");
        post(cand.token, "/api/v1/requests/" + req + "/proofs", Map.of("type", "REFERRAL", "fileId", atsEmail)).andExpect(status().isCreated());
        post(cand.token, "/api/v1/requests/" + req + "/proofs", Map.of("type", "INTERVIEW", "fileId", atsEmail))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("PROOF_NOT_APPLICABLE"));
        assertThat(body(get(cand.token, "/api/v1/requests/" + req + "/proofs"))).hasSize(2);
        get(cand.token, "/api/v1/files/" + referralProof + "/download-url").andExpect(status().isOk());

        // ------------------------------------------------ phase 6: Direct payment + commission
        // a second post by the same referrer, made before any commission is due (used for the overdue check below)
        long opp2 = body(post(direct.token, "/api/v1/opportunities", Map.of("title", "ML Engineer", "specialization", "data-engineering",
                "jobLink", "https://globex.test/jobs/" + SEQ.incrementAndGet(), "capacity", 3))).get("id").asLong();
        post(cand.token, "/api/v1/requests/" + req + "/interview", Map.of()).andExpect(jsonPath("$.status").value("INTERVIEW_SCHEDULED"));
        // the interview locks the job seeker's points until they pay with a proof
        get(cand.token, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(true))
                .andExpect(jsonPath("$.balance").value(0)).andExpect(jsonPath("$.lockedRequestId").value(Math.toIntExact(req)));
        post(cand.token, "/api/v1/requests", Map.of("offerId", offerOf(opp2, 0)))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("POINTS_LOCKED_PAYMENT_DUE"));
        JsonNode pay = body(get(cand.token, "/api/v1/requests/" + req + "/payment").andExpect(status().isOk()));
        assertThat(pay.get("status").asText()).isEqualTo("DUE");
        assertThat(pay.get("amount").decimalValue()).isEqualByComparingTo("300");
        assertThat(pay.get("instructions").get("payTo").asText()).isEqualTo("01099990001");   // Direct: referrer's InstaPay
        assertThat(pay.get("instructions").get("payToName").asText()).isEqualTo("AHMED R**** J****");
        assertThat(pay.has("commissionAmount")).isFalse();                                     // candidate doesn't see the cut
        JsonNode payRef = body(get(direct.token, "/api/v1/requests/" + req + "/payment"));
        assertThat(payRef.get("referrerNet").decimalValue()).isEqualByComparingTo("240");      // 300 - 20%
        assertThat(payRef.has("instructions")).isFalse();

        post(direct.token, "/api/v1/requests/" + req + "/payment/remind", Map.of()).andExpect(status().isOk());
        post(direct.token, "/api/v1/requests/" + req + "/payment/remind", Map.of())
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("REMINDED_RECENTLY"));

        long transfer = upload(cand.token, "PROOF", "png");
        post(cand.token, "/api/v1/requests/" + req + "/payment/mark-paid", Map.of("fileId", transfer))
                .andExpect(jsonPath("$.status").value("MARKED_PAID"));
        // paid with a proof: the points are back
        get(cand.token, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(false))
                .andExpect(jsonPath("$.balance").value(org.hamcrest.Matchers.greaterThan(0)));
        post(direct.token, "/api/v1/requests/" + req + "/payment/confirm", Map.of()).andExpect(jsonPath("$.status").value("CONFIRMED"));
        get(cand.token, "/api/v1/requests/" + req).andExpect(jsonPath("$.status").value("COMPLETED"));

        JsonNode dues = body(get(direct.token, "/api/v1/referrer/commissions"));
        assertThat(dues.get(0).get("amount").decimalValue()).isEqualByComparingTo("60");
        // where to send it: our InstaPay, with the name as InstaPay shows it and the pay link
        assertThat(dues.get(0).get("instructions").get("payTo").asText()).isEqualTo("01112223334");
        assertThat(dues.get(0).get("instructions").get("payToName").asText()).isEqualTo("PROLINK T***");
        assertThat(dues.get(0).get("instructions").get("payLink").asText()).isEqualTo("https://ipn.eg/S/prolink/instapay/Ab12Cd");
        long dueId = dues.get(0).get("id").asLong();
        // an unpaid commission blocks posting right away (not only once overdue)
        post(direct.token, "/api/v1/opportunities", Map.of("title", "Blocked", "specialization", "data-engineering",
                "jobLink", "https://globex.test/jobs/" + SEQ.incrementAndGet(), "capacity", 3))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("COMMISSION_UNPAID"));

        // Overdue commission blocks accepting (due date pushed into the past via the config).
        put(admin, "/api/v1/admin/settings", Map.of("payment.commissionOverdueDays", "0")).andExpect(status().isOk());
        User cand2 = candidate();
        long req2 = body(post(cand2.token, "/api/v1/requests", Map.of("offerId", offerOf(opp2, 0)))).get("id").asLong();
        jdbcBackdateCommission(admin, dueId);
        post(direct.token, "/api/v1/requests/" + req2 + "/accept", Map.of())
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("COMMISSION_OVERDUE"));
        long commissionProof = upload(direct.token, "PROOF", "png");
        post(direct.token, "/api/v1/referrer/commissions/" + dueId + "/proof", Map.of("fileId", commissionProof))
                .andExpect(jsonPath("$.status").value("PROOF_UPLOADED"));
        // the proof is enough to post again (an admin confirms it later)
        post(direct.token, "/api/v1/opportunities", Map.of("title", "Posting again", "specialization", "data-engineering",
                "jobLink", "https://globex.test/jobs/" + SEQ.incrementAndGet(), "capacity", 3)).andExpect(status().isCreated());
        assertThat(body(get(admin, "/api/v1/notifications")).toString()).contains("ADMIN_COMMISSION_TO_CONFIRM");
        // the admin finds a problem with the proof: posting stops until a new proof comes in
        post(admin, "/api/v1/admin/commissions/" + dueId + "/reject", Map.of("reason", " "))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("REASON_REQUIRED"));
        post(admin, "/api/v1/admin/commissions/" + dueId + "/reject", Map.of("reason", "The amount is 50, not 60"))
                .andExpect(jsonPath("$.status").value("PROOF_REJECTED")).andExpect(jsonPath("$.rejectReason").value("The amount is 50, not 60"));
        assertThat(body(get(direct.token, "/api/v1/notifications")).toString()).contains("COMMISSION_PROOF_REJECTED");
        post(direct.token, "/api/v1/opportunities", Map.of("title", "Blocked again", "specialization", "data-engineering",
                "jobLink", "https://globex.test/jobs/" + SEQ.incrementAndGet(), "capacity", 3))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("COMMISSION_PROOF_REJECTED"));
        post(direct.token, "/api/v1/referrer/commissions/" + dueId + "/proof", Map.of("fileId", upload(direct.token, "PROOF", "png")))
                .andExpect(jsonPath("$.status").value("PROOF_UPLOADED")).andExpect(jsonPath("$.rejectReason").doesNotExist());
        post(direct.token, "/api/v1/opportunities", Map.of("title", "Posting once more", "specialization", "data-engineering",
                "jobLink", "https://globex.test/jobs/" + SEQ.incrementAndGet(), "capacity", 3)).andExpect(status().isCreated());
        post(admin, "/api/v1/admin/commissions/" + dueId + "/confirm", Map.of()).andExpect(jsonPath("$.status").value("CONFIRMED"));
        // The referrer's commission transfer stays between referrer and platform (could de-anonymize them).
        assertThat(body(get(cand.token, "/api/v1/requests/" + req + "/proofs")).toString()).doesNotContain("COMMISSION");
        assertThat(body(get(direct.token, "/api/v1/requests/" + req + "/proofs")).toString()).contains("COMMISSION");
        get(cand.token, "/api/v1/files/" + commissionProof + "/download-url").andExpect(status().isForbidden());
        post(direct.token, "/api/v1/requests/" + req2 + "/accept", Map.of()).andExpect(jsonPath("$.status").value("ACCEPTED"));
        put(admin, "/api/v1/admin/settings", Map.of("payment.commissionOverdueDays", "7")).andExpect(status().isOk());

        // Admin message into the request chat: visible to both parties as the platform, even after completion.
        post(admin, "/api/v1/requests/" + req + "/chat", Map.of("body", "Platform here: all good, closing the case."))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.senderRole").value("ADMIN"));
        JsonNode candChat = body(get(cand.token, "/api/v1/requests/" + req + "/chat"));
        assertThat(candChat.get(candChat.size() - 1).get("senderRole").asText()).isEqualTo("ADMIN");
        // completed (fee confirmed): the chat stays open for chat.openDaysAfterCompletion days, to prepare for the interview
        get(cand.token, "/api/v1/requests/" + req).andExpect(jsonPath("$.chatOpenUntil").isNotEmpty());
        post(cand.token, "/api/v1/requests/" + req + "/chat", Map.of("body", "thanks, any tips for the interview?"))
                .andExpect(status().isCreated());
        // after that window it is read-only (0 days: closed at once)
        try {
            put(admin, "/api/v1/admin/settings", Map.of("chat.openDaysAfterCompletion", "0")).andExpect(status().isOk());
            post(cand.token, "/api/v1/requests/" + req + "/chat", Map.of("body", "thanks"))
                    .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("CHAT_CLOSED"));
        } finally {
            put(admin, "/api/v1/admin/settings", Map.of("chat.openDaysAfterCompletion", "14")).andExpect(status().isOk());
        }

        // ------------------------------------------------ phase 6: Via-platform payment + payout
        User cand3 = candidate();
        long offerPlatform = offerOf(opp, 1);
        long req3 = body(post(cand3.token, "/api/v1/requests", Map.of("offerId", offerPlatform))).get("id").asLong();
        post(platform.token, "/api/v1/requests/" + req3 + "/accept", Map.of()).andExpect(jsonPath("$.payoutMode").value("PLATFORM"));
        post(platform.token, "/api/v1/requests/" + req3 + "/referred", Map.of()).andExpect(status().isOk());
        // Referrer claims the interview; the candidate disputes it -> report case for admin.
        post(platform.token, "/api/v1/requests/" + req3 + "/interview", Map.of()).andExpect(status().isOk());
        get(cand3.token, "/api/v1/requests/" + req3 + "/payment").andExpect(status().isNotFound());   // not due until confirmed
        long dispute = body(post(cand3.token, "/api/v1/requests/" + req3 + "/interview/dispute", Map.of("description", "No interview yet"))
                .andExpect(status().isCreated())).get("id").asLong();
        get(cand3.token, "/api/v1/requests/" + req3).andExpect(jsonPath("$.disputed").value(true));
        // "it didn't happen" doesn't free the job seeker: still on hold until the admin decides
        get(cand3.token, "/api/v1/candidate/points").andExpect(jsonPath("$.locked").value(true))
                .andExpect(jsonPath("$.lockedRequestId").value(req3));
        JsonNode caseFile = body(get(admin, "/api/v1/admin/reports/" + dispute));
        assertThat(caseFile.get("history")).isNotEmpty();
        // a dispute can't just be dismissed: the admin has to decide whether the interview happened
        post(admin, "/api/v1/admin/reports/" + dispute + "/resolve", Map.of("action", "DISMISS"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("DISPUTE_NEEDS_DECISION"));
        post(admin, "/api/v1/admin/reports/" + dispute + "/resolve", Map.of("action", "CONFIRM_INTERVIEW", "resolution", "HR confirmed by email"))
                .andExpect(jsonPath("$.status").value("ACTION_TAKEN"));
        get(cand3.token, "/api/v1/requests/" + req3).andExpect(jsonPath("$.disputed").value(false));

        JsonNode pay3 = body(get(cand3.token, "/api/v1/requests/" + req3 + "/payment"));
        assertThat(pay3.get("mode").asText()).isEqualTo("PLATFORM");
        assertThat(pay3.get("instructions").get("payTo").asText()).isEqualTo("01112223334");   // ours, not the referrer's
        assertThat(pay3.get("instructions").get("payToName").asText()).isEqualTo("PROLINK T***");
        assertThat(pay3.get("instructions").get("payLink").asText()).isEqualTo("https://ipn.eg/S/prolink/instapay/Ab12Cd");
        post(platform.token, "/api/v1/requests/" + req3 + "/payment/confirm", Map.of()).andExpect(status().isForbidden());
        post(cand3.token, "/api/v1/requests/" + req3 + "/payment/mark-paid", Map.of("fileId", upload(cand3.token, "PROOF", "png")))
                .andExpect(status().isOk());
        long paymentId = pay3.get("id").asLong();
        assertThat(body(get(admin, "/api/v1/notifications")).toString()).contains("ADMIN_PAYMENT_TO_CONFIRM");
        assertThat(body(get(admin, "/api/v1/admin/payments?status=MARKED_PAID&mode=PLATFORM")).toString()).contains("\"id\":" + paymentId);
        post(admin, "/api/v1/admin/payments/" + paymentId + "/confirm", Map.of()).andExpect(jsonPath("$.status").value("CONFIRMED"));
        post(admin, "/api/v1/admin/payments/" + paymentId + "/payout", Map.of("reference", "IPN-778899"))
                .andExpect(jsonPath("$.status").value("PAYOUT_SENT")).andExpect(jsonPath("$.referrerNet").value(150.0));
        get(platform.token, "/api/v1/requests/" + req3).andExpect(jsonPath("$.status").value("COMPLETED"));

        // ------------------------------------------------ phase 7: report + block
        User cand4 = candidate();
        long req4 = body(post(cand4.token, "/api/v1/requests", Map.of("offerId", offerPlatform))).get("id").asLong();
        post(platform.token, "/api/v1/requests/" + req4 + "/reports", Map.of("reason", "ABUSE", "description", "x"))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("REPORT_NOT_APPLICABLE"));
        post(platform.token, "/api/v1/requests/" + req4 + "/accept", Map.of()).andExpect(status().isOk());
        long reportId = body(post(platform.token, "/api/v1/requests/" + req4 + "/reports",
                Map.of("reason", "ABUSE", "description", "Insulting messages", "attachmentFileIds", List.of(upload(platform.token, "PROOF", "png"))))
                .andExpect(status().isCreated())).get("id").asLong();
        assertThat(body(get(admin, "/api/v1/admin/reports")).toString()).contains("\"id\":" + reportId);
        assertThat(body(get(admin, "/api/v1/notifications")).toString()).contains("ADMIN_NEW_REPORT");
        assertThat(body(get(cand4.token, "/api/v1/notifications")).toString()).contains("REPORT_OPENED");   // the other side is told
        post(cand4.token, "/api/v1/admin/reports/" + reportId + "/resolve", Map.of("action", "DISMISS")).andExpect(status().isForbidden());

        // Also give cand4 a pending request elsewhere so the block has something to cancel.
        long req5 = body(post(cand4.token, "/api/v1/requests", Map.of("offerId", offerOf(opp2, 0)))).get("id").asLong();
        post(admin, "/api/v1/admin/reports/" + reportId + "/resolve", Map.of("action", "BLOCK_REPORTED", "resolution", "Abuse confirmed"))
                .andExpect(status().isOk());

        get(cand4.token, "/api/v1/me").andExpect(status().isUnauthorized());                 // access cut immediately
        login(cand4.username, "password123", 403);                                               // ACCOUNT_BLOCKED
        // the reported request ends as done on the referrer's side; the job seeker's other open request is cancelled
        get(platform.token, "/api/v1/requests/" + req4).andExpect(jsonPath("$.status").value("COMPLETED"));
        get(direct.token, "/api/v1/requests/" + req5).andExpect(jsonPath("$.status").value("CANCELLED"));
        // the blocked user's username stays taken (in any case) and their LinkedIn can't sign up again
        post(null, "/api/v1/auth/register", Map.of("username", cand4.username.toUpperCase(), "password", "password123",
                "role", "CANDIDATE", "fullName", "Again", "linkedinUrl", "linkedin.com/in/fresh-" + SEQ.incrementAndGet()))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("USERNAME_TAKEN"));
        post(null, "/api/v1/auth/register", Map.of("username", "again" + SEQ.incrementAndGet(), "password", "password123",
                "role", "CANDIDATE", "fullName", "Again", "linkedinUrl", cand4.linkedin))
                .andExpect(status().isForbidden()).andExpect(jsonPath("$.code").value("BLACKLISTED"));

        long cand4Id = body(get(admin, "/api/v1/admin/users?q=" + cand4.username)).get("content").get(0).get("id").asLong();
        post(admin, "/api/v1/admin/users/" + cand4Id + "/unblock", Map.of()).andExpect(jsonPath("$.status").value("ACTIVE"));
        login(cand4.username, "password123", 200);

        // Blocking a referrer closes their open offers and refunds pending candidates.
        User cand6 = candidate();
        long req6 = body(post(cand6.token, "/api/v1/requests", Map.of("offerId", offerPlatform))).get("id").asLong();
        get(cand6.token, "/api/v1/candidate/points").andExpect(jsonPath("$.balance").value(9));
        long platformId = body(get(admin, "/api/v1/admin/users?q=" + platform.username)).get("content").get(0).get("id").asLong();
        post(admin, "/api/v1/admin/users/" + platformId + "/block", Map.of("reason", "Did not refer")).andExpect(jsonPath("$.status").value("BLOCKED"));
        get(cand6.token, "/api/v1/requests/" + req6).andExpect(jsonPath("$.status").value("OPPORTUNITY_DELETED"));
        get(cand6.token, "/api/v1/candidate/points").andExpect(jsonPath("$.balance").value(9)); // points never come back

        // ------------------------------------------------ admin stats
        JsonNode stats = body(get(admin, "/api/v1/admin/stats").andExpect(status().isOk()));
        assertThat(stats.get("gmv").decimalValue()).isGreaterThanOrEqualTo(new java.math.BigDecimal("500"));
        assertThat(stats.get("revenueCollected").decimalValue()).isGreaterThanOrEqualTo(new java.math.BigDecimal("110")); // 60 + 50
        assertThat(stats.get("requests").get("COMPLETED").asLong()).isGreaterThanOrEqualTo(2);
    }

    // ------------------------------------------------------------------ helpers

    @Autowired javax.sql.DataSource dataSource;

    private void jdbcBackdateCommission(String adminIgnored, long id) throws Exception {
        try (var c = dataSource.getConnection(); var st = c.prepareStatement("update commission_dues set due_at = now() - interval '1 day' where id = ?")) {
            st.setLong(1, id);
            st.executeUpdate();
        }
    }

    @Test
    void directPayoutNeedsInstapayDetailsToPost() throws Exception {
        String admin = login("admin_test.local", "admin-pass-123");
        User u = verifiedReferrer(admin, "Instapay Co " + SEQ.incrementAndGet(), "PLATFORM", null);
        put(u.token, "/api/v1/referrer/profile", Map.of("payoutMode", "DIRECT", "instapayNumber", "01012345678", "instapayName", "MONA R****"))
                .andExpect(status().isOk());
        // the details went missing (an older account): posting asks for them first
        try (var c = dataSource.getConnection(); var st = c.prepareStatement("update referrer_profiles set instapay_name = null where user_id = ?")) {
            st.setLong(1, body(get(u.token, "/api/v1/referrer/profile")).get("userId").asLong());
            st.executeUpdate();
        }
        post(u.token, "/api/v1/opportunities", Map.of("title", "Needs payout", "specialization", "data-engineering",
                "jobLink", "https://instapay.test/jobs/" + SEQ.incrementAndGet(), "capacity", 3))
                .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("PAYOUT_DETAILS_REQUIRED"));
        put(u.token, "/api/v1/referrer/profile", Map.of("instapayName", "MONA R****")).andExpect(status().isOk());
        post(u.token, "/api/v1/opportunities", Map.of("title", "Has payout", "specialization", "data-engineering",
                "jobLink", "https://instapay.test/jobs/" + SEQ.incrementAndGet(), "capacity", 3)).andExpect(status().isCreated());
    }

    @Test
    void categoriesAreSavedAndFilterJobs() throws Exception {
        User c = candidate();
        get(c.token, "/api/v1/me/categories").andExpect(jsonPath("$.categories").isEmpty());
        put(c.token, "/api/v1/me/categories", Map.of("categories", java.util.List.of("design-and-creative", "software-and-it", "software-and-it")))
                .andExpect(jsonPath("$.categories.length()").value(2))
                .andExpect(jsonPath("$.categories[0]").value("software-and-it"));
        put(c.token, "/api/v1/me/categories", Map.of("categories", java.util.List.of("no-such-field")))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_FIELD"));
        // several fields at once, comma separated: every job is in one of them
        JsonNode page = body(get(c.token, "/api/v1/opportunities?field=software-and-it,design-and-creative&size=50"));
        for (JsonNode o : page.get("content")) {
            assertThat(o.get("field").get("code").asText()).isIn("software-and-it", "design-and-creative");
        }
    }

    @Test
    void platformInstapaySettingsAreCheckedAndNeededForPlatformPayouts() throws Exception {
        String admin = login("admin_test.local", "admin-pass-123");
        put(admin, "/api/v1/admin/settings", Map.of("payment.platformInstapayName", "Prolink Team"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_INSTAPAY_NAME"));
        put(admin, "/api/v1/admin/settings", Map.of("payment.platformInstapay", "011 222"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_INSTAPAY"));
        put(admin, "/api/v1/admin/settings", Map.of("payment.platformInstapayLink", "https://evil.test/pay"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INVALID_INSTAPAY_LINK"));
        get(admin, "/api/v1/admin/settings").andExpect(jsonPath("$['payment.platformInstapayName']").value("PROLINK T***"));

        User u = register("REFERRER");
        try {
            // no number of ours: nobody could pay through ProLink, so referrers can't choose it
            put(admin, "/api/v1/admin/settings", Map.of("payment.platformInstapay", "")).andExpect(status().isOk());
            put(u.token, "/api/v1/referrer/profile", Map.of("payoutMode", "PLATFORM"))
                    .andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("PLATFORM_PAYOUT_UNAVAILABLE"));
        } finally {
            put(admin, "/api/v1/admin/settings", Map.of("payment.platformInstapay", "01112223334")).andExpect(status().isOk());
        }
        put(u.token, "/api/v1/referrer/profile", Map.of("payoutMode", "PLATFORM")).andExpect(status().isOk());
    }

    @Test
    void photoNameAndPrivacySaveWithoutInstapayDetails() throws Exception {
        User u = register("REFERRER");   // starts on direct payout with no InstaPay number yet
        put(u.token, "/api/v1/referrer/profile", Map.of("displayMode", "ANONYMOUS", "nickname", nick(), "showRoleTitle", true))
                .andExpect(status().isOk()).andExpect(jsonPath("$.displayMode").value("ANONYMOUS"));
        put(u.token, "/api/v1/referrer/profile", Map.of("fullName", "New Name", "payoutMode", "DIRECT"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.fullName").value("New Name"));
        // a save that is about payout still needs the InstaPay details
        put(u.token, "/api/v1/referrer/profile", Map.of("payoutMode", "PLATFORM")).andExpect(status().isOk());
        put(u.token, "/api/v1/referrer/profile", Map.of("payoutMode", "DIRECT"))
                .andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("INSTAPAY_REQUIRED"));
    }

    private User verifiedReferrer(String admin, String company, String payout, String instapay) throws Exception {
        User u = register("REFERRER");
        post(u.token, "/api/v1/referrer/verification", Map.of("companyName", company, "roleTitle", "Engineer")).andExpect(status().isCreated());
        JsonNode queue = body(get(admin, "/api/v1/admin/verifications"));
        for (JsonNode v : queue) {
            if (v.get("username").asText().equals(u.username)) post(admin, "/api/v1/admin/verifications/" + v.get("id").asLong() + "/approve", Map.of());
        }
        Map<String, Object> profile = new java.util.HashMap<>(Map.of("displayMode", "ANONYMOUS", "payoutMode", payout, "nickname", nick()));
        if (instapay != null) { profile.put("instapayNumber", instapay); profile.put("instapayName", "ahmed  r**** j****"); }
        put(u.token, "/api/v1/referrer/profile", profile).andExpect(jsonPath("$.verificationStatus").value("VERIFIED"));
        return u;
    }

    private User candidate() throws Exception {
        User u = register("CANDIDATE");
        post(u.token, "/api/v1/candidate/cvs", Map.of("label", "Backend", "url", "https://drive.google.com/file/d/test-cv/view")).andExpect(status().isCreated());
        return u;
    }

    private User register(String role) throws Exception {
        int n = SEQ.incrementAndGet();
        String username = role.toLowerCase() + n + "_p57";
        String linkedin = "linkedin.com/in/p57-" + n;
        String token = body(post(null, "/api/v1/auth/register", Map.of("username", username, "password", "password123", "role", role,
                "fullName", role + " " + n, "linkedinUrl", linkedin)).andExpect(status().isCreated()))
                .get("accessToken").asText();
        return new User(token, username, linkedin);
    }

    private long offerOf(long opportunityId, int index) throws Exception {
        JsonNode cards = body(get(null, "/api/v1/opportunities/" + opportunityId + "/offers"));
        // cards are sorted by price; pick by creation order instead via offerId
        long[] ids = new long[cards.size()];
        for (int i = 0; i < cards.size(); i++) ids[i] = cards.get(i).get("offerId").asLong();
        java.util.Arrays.sort(ids);
        return ids[index];
    }

    private long upload(String token, String purpose, String kind) throws Exception {
        byte[] bytes = kind.equals("pdf") ? "%PDF-1.4 test".getBytes(StandardCharsets.US_ASCII)
                : new byte[] {(byte) 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0};
        MockMultipartFile file = new MockMultipartFile("file", "f." + kind, kind.equals("pdf") ? "application/pdf" : "image/png", bytes);
        return body(mvc.perform(multipart("/api/v1/files").file(file).param("purpose", purpose)
                .header("Authorization", "Bearer " + token)).andExpect(status().isCreated())).get("id").asLong();
    }

    private String login(String username, String password) throws Exception {
        return body(post(null, "/api/v1/auth/login", Map.of("username", username, "password", password)).andExpect(status().isOk()))
                .get("accessToken").asText();
    }

    private void login(String username, String password, int expected) throws Exception {
        post(null, "/api/v1/auth/login", Map.of("username", username, "password", password)).andExpect(status().is(expected));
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

    private JsonNode body(ResultActions r) throws Exception {
        return json.readTree(r.andReturn().getResponse().getContentAsString(StandardCharsets.UTF_8));
    }

    private static final java.util.concurrent.atomic.AtomicInteger NICK = new java.util.concurrent.atomic.AtomicInteger();

    private static String nick() { return "Test Nick " + NICK.incrementAndGet() + " " + System.nanoTime() % 100000; }
}
