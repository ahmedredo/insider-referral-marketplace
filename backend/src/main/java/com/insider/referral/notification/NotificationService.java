package com.insider.referral.notification;

import java.time.Clock;
import java.time.Instant;
import java.util.Collection;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.common.ApiException;

@Service
public class NotificationService {
    /** Published inside the transaction; delivered (WebSocket / email / push) only after commit. */
    public record NotificationCreated(Long notificationId, Long userId, NotificationType type, Map<String, Object> payload) {}

    private final NotificationRepository repo;
    private final ApplicationEventPublisher events;
    private final ObjectMapper mapper;
    private final Clock clock;

    public NotificationService(NotificationRepository repo, ApplicationEventPublisher events, ObjectMapper mapper, Clock clock) {
        this.repo = repo;
        this.events = events;
        this.mapper = mapper;
        this.clock = clock;
    }

    @Transactional
    public void notify(Long userId, NotificationType type, Map<String, Object> payload) {
        Notification n = new Notification();
        n.setUserId(userId);
        n.setType(type);
        try {
            n.setPayloadJson(mapper.writeValueAsString(payload));
        } catch (JsonProcessingException e) {
            throw new IllegalStateException(e);
        }
        n.setCreatedAt(Instant.now(clock));
        repo.save(n);
        events.publishEvent(new NotificationCreated(n.getId(), userId, type, payload));
    }

    /**
     * Like notify, but while the user hasn't read the previous one with the same group key, that one is
     * updated (count + 1, moved to the top) instead of adding another. Used for chat: one notification per
     * conversation, cleared when the chat is read.
     */
    @Transactional
    public void notifyGrouped(Long userId, NotificationType type, String groupKey, Map<String, Object> payload) {
        Notification n = repo.findFirstByUserIdAndGroupKeyAndReadAtIsNullOrderByIdDesc(userId, groupKey).orElse(null);
        int count = 1;
        if (n != null) {
            try {
                count = mapper.readTree(n.getPayloadJson()).path("count").asInt(1) + 1;
            } catch (JsonProcessingException e) {
                count = 2;
            }
        } else {
            n = new Notification();
            n.setUserId(userId);
            n.setType(type);
            n.setGroupKey(groupKey);
        }
        Map<String, Object> full = new HashMap<>(payload);
        full.put("count", count);
        try {
            n.setPayloadJson(mapper.writeValueAsString(full));
        } catch (JsonProcessingException e) {
            throw new IllegalStateException(e);
        }
        n.setCreatedAt(Instant.now(clock));
        repo.save(n);
        events.publishEvent(new NotificationCreated(n.getId(), userId, type, full));
    }

    @Transactional
    public void markGroupRead(Long userId, String groupKey) {
        repo.markGroupRead(userId, groupKey, Instant.now(clock));
    }

    @Transactional
    public void notifyAll(Collection<Long> userIds, NotificationType type, Map<String, Object> payload) {
        userIds.forEach(id -> notify(id, type, payload));
    }

    public List<Notification> list(Long userId, int page, int size) {
        return repo.findByUserIdOrderByCreatedAtDesc(userId, PageRequest.of(page, Math.min(size, 100)));
    }

    public long unreadCount(Long userId) { return repo.countByUserIdAndReadAtIsNull(userId); }

    @Transactional
    public void markRead(Long userId, Long id) {
        Notification n = repo.findByIdAndUserId(id, userId).orElseThrow(() -> ApiException.notFound("Notification"));
        if (n.getReadAt() == null) n.setReadAt(Instant.now(clock));
    }

    @Transactional
    public void markAllRead(Long userId) { repo.markAllRead(userId, Instant.now(clock)); }
}
