package com.insider.referral.notification;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import org.junit.jupiter.api.Test;
import org.springframework.context.ApplicationEventPublisher;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.user.UserRepository;

/** Fewer alerts: grouped notifications stay quiet when they're updated again soon, and email is kept for what matters. */
class NotificationQuietTest {
    static final Instant NOW = Instant.parse("2026-12-08T10:00:00Z");

    final NotificationRepository repo = mock(NotificationRepository.class);
    final List<Object> published = new ArrayList<>();
    final ApplicationEventPublisher events = published::add;
    final NotificationService service = new NotificationService(repo, events, new ObjectMapper(),
            Clock.fixed(NOW, ZoneOffset.UTC), mock(UserRepository.class));

    Notification unread(Instant updatedAt, int count) {
        Notification n = new Notification();
        n.setId(5L);
        n.setUserId(1L);
        n.setType(NotificationType.NEW_CHAT_MESSAGE);
        n.setGroupKey("chat:9");
        n.setPayloadJson("{\"count\":" + count + "}");
        n.setCreatedAt(updatedAt);
        return n;
    }

    NotificationService.NotificationCreated last() {
        return (NotificationService.NotificationCreated) published.get(published.size() - 1);
    }

    @Test
    void firstMessageAlerts() {
        when(repo.findFirstByUserIdAndGroupKeyAndReadAtIsNullOrderByIdDesc(1L, "chat:9")).thenReturn(Optional.empty());
        when(repo.save(any())).thenAnswer(i -> i.getArgument(0));
        service.notifyGrouped(1L, NotificationType.NEW_CHAT_MESSAGE, "chat:9", Map.of("requestId", 9));
        assertThat(last().repeat()).isFalse();
        assertThat(last().payload()).containsEntry("count", 1);
    }

    @Test
    void moreMessagesSoonAfterStayQuiet() {
        when(repo.findFirstByUserIdAndGroupKeyAndReadAtIsNullOrderByIdDesc(1L, "chat:9"))
                .thenReturn(Optional.of(unread(NOW.minus(Duration.ofMinutes(5)), 1)));
        service.notifyGrouped(1L, NotificationType.NEW_CHAT_MESSAGE, "chat:9", Map.of("requestId", 9));
        assertThat(last().repeat()).isTrue();
        assertThat(last().payload()).containsEntry("count", 2);
    }

    @Test
    void aMessageAfterALongPauseAlertsAgain() {
        when(repo.findFirstByUserIdAndGroupKeyAndReadAtIsNullOrderByIdDesc(1L, "chat:9"))
                .thenReturn(Optional.of(unread(NOW.minus(Duration.ofHours(2)), 3)));
        service.notifyGrouped(1L, NotificationType.NEW_CHAT_MESSAGE, "chat:9", Map.of("requestId", 9));
        assertThat(last().repeat()).isFalse();
        assertThat(last().payload()).containsEntry("count", 4);
    }

    @Test
    void severalJobAlertsBecomeOneThatOpensTheJobList() {
        Notification n = unread(NOW.minus(Duration.ofMinutes(1)), 1);
        n.setType(NotificationType.NEW_OPPORTUNITY_MATCH);
        n.setGroupKey("jobs:NEW_OPPORTUNITY_MATCH");
        when(repo.findFirstByUserIdAndGroupKeyAndReadAtIsNullOrderByIdDesc(1L, "jobs:NEW_OPPORTUNITY_MATCH")).thenReturn(Optional.of(n));
        service.notifyAllGrouped(List.of(1L), NotificationType.NEW_OPPORTUNITY_MATCH,
                Map.of("title", "QA Lead", "company", "Acme", "link", "/opportunities/7"), "/opportunities");
        assertThat(last().payload()).containsEntry("link", "/opportunities").containsEntry("variant", "MANY")
                .doesNotContainKey(NotificationService.LINK_WHEN_MANY);
        assertThat(NotificationTexts.body(NotificationType.NEW_OPPORTUNITY_MATCH, last().payload()))
                .isEqualTo("2 new opportunities match what you're looking for. Latest: QA Lead at Acme.");
    }

    @Test
    void oneJobAlertOpensThatJob() {
        when(repo.findFirstByUserIdAndGroupKeyAndReadAtIsNullOrderByIdDesc(1L, "jobs:NEW_OPPORTUNITY_MATCH")).thenReturn(Optional.empty());
        when(repo.save(any())).thenAnswer(i -> i.getArgument(0));
        service.notifyAllGrouped(List.of(1L), NotificationType.NEW_OPPORTUNITY_MATCH,
                Map.of("title", "QA Lead", "company", "Acme", "link", "/opportunities/7"), "/opportunities");
        assertThat(last().payload()).containsEntry("link", "/opportunities/7").doesNotContainKey("variant");
    }

    @Test
    void emailOnlyForWhatMatters() {
        assertThat(NotificationChannels.emails(NotificationType.NEW_REQUEST)).isFalse();
        assertThat(NotificationChannels.emails(NotificationType.NEW_CHAT_MESSAGE)).isFalse();
        assertThat(NotificationChannels.emails(NotificationType.REQUEST_STATUS_CHANGED)).isFalse();
        assertThat(NotificationChannels.emails(NotificationType.NEW_OPPORTUNITY_MATCH)).isFalse();
        assertThat(NotificationChannels.emails(NotificationType.PAYMENT_DUE)).isFalse();
        assertThat(NotificationChannels.emails(NotificationType.VERIFICATION_APPROVED)).isFalse();
        assertThat(NotificationChannels.EMAIL).containsExactlyInAnyOrder(NotificationType.ACCOUNT_APPROVED,
                NotificationType.ACCOUNT_REJECTED, NotificationType.ACCOUNT_BLOCKED, NotificationType.ACCOUNT_UNBLOCKED);
    }
}
