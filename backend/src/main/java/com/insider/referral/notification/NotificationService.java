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
import com.insider.referral.user.UserRepository;

@Service
public class NotificationService {
    /** Published inside the transaction; delivered (WebSocket / email / push) only after commit. */
    public record NotificationCreated(Long notificationId, Long userId, NotificationType type, Map<String, Object> payload) {}

    private final NotificationRepository repo;
    private final ApplicationEventPublisher events;
    private final ObjectMapper mapper;
    private final Clock clock;
    private final UserRepository users;

    public NotificationService(NotificationRepository repo, ApplicationEventPublisher events, ObjectMapper mapper, Clock clock,
                               UserRepository users) {
        this.users = users;
        this.repo = repo;
        this.events = events;
        this.mapper = mapper;
        this.clock = clock;
    }

    /**
     * Steps of one referral request. Each person keeps a single notification per request for these: the next step
     * replaces it (new text, unread again, back on top) instead of piling up. A job seeker has one request per
     * opportunity, so that is one notification per opportunity; a referrer gets one per job seeker. Chat has its own.
     */
    static final java.util.Set<NotificationType> REQUEST_STEPS = java.util.EnumSet.of(
            NotificationType.NEW_REQUEST, NotificationType.REQUEST_STATUS_CHANGED, NotificationType.REQUEST_EXPIRING_SOON,
            NotificationType.PAYMENT_DUE, NotificationType.PAYMENT_REMINDER, NotificationType.PAYMENT_MARKED_PAID,
            NotificationType.PAYMENT_CONFIRMED, NotificationType.REPORT_OPENED, NotificationType.REPORT_OUTCOME,
            NotificationType.INTERVIEW_CONFIRM_NEEDED);

    static String requestGroup(Object requestId) { return "request:" + requestId; }

    @Transactional
    public void notify(Long userId, NotificationType type, Map<String, Object> payload) {
        Object requestId = payload.get("requestId");
        Notification n = null;
        if (requestId != null && REQUEST_STEPS.contains(type)) {
            String group = requestGroup(requestId);
            n = repo.findFirstByUserIdAndGroupKeyOrderByIdDesc(userId, group).orElse(null);
            if (n == null) {
                n = new Notification();
                n.setGroupKey(group);
            }
            n.setReadAt(null);
        } else {
            n = new Notification();
        }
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

    /**
     * New work for the admins (an account to review, a report, a payment to confirm). One notification per kind
     * while unread: the next one updates it ("3 accounts waiting") instead of piling up.
     */
    @Transactional
    public void notifyAdmins(NotificationType type, Map<String, Object> payload) {
        for (Long admin : users.findActiveAdminIds()) notifyGrouped(admin, type, "admin:" + type.name(), payload);
    }

    @Transactional
    public void notifyAll(Collection<Long> userIds, NotificationType type, Map<String, Object> payload) {
        userIds.forEach(id -> notify(id, type, payload));
    }

    public List<Notification> list(Long userId, int page, int size) { return list(userId, page, size, false); }

    /** @param withoutChat leave out chat messages (the phone apps show those in the chat tab, and as push alerts) */
    public List<Notification> list(Long userId, int page, int size, boolean withoutChat) {
        PageRequest p = PageRequest.of(page, Math.min(size, 100));
        return withoutChat ? repo.findByUserIdAndTypeNotOrderByCreatedAtDesc(userId, NotificationType.NEW_CHAT_MESSAGE, p)
                : repo.findByUserIdOrderByCreatedAtDesc(userId, p);
    }

    public long unreadCount(Long userId) { return unreadCount(userId, false); }

    public long unreadCount(Long userId, boolean withoutChat) {
        return withoutChat ? repo.countByUserIdAndReadAtIsNullAndTypeNot(userId, NotificationType.NEW_CHAT_MESSAGE)
                : repo.countByUserIdAndReadAtIsNull(userId);
    }

    @Transactional
    public void markRead(Long userId, Long id) {
        Notification n = repo.findByIdAndUserId(id, userId).orElseThrow(() -> ApiException.notFound("Notification"));
        if (n.getReadAt() == null) n.setReadAt(Instant.now(clock));
    }

    @Transactional
    public void markAllRead(Long userId) { repo.markAllRead(userId, Instant.now(clock)); }
}
