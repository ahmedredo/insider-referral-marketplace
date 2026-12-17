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
    /**
     * Published inside the transaction; delivered (WebSocket / email / push) only after commit. {@code repeat}: this
     * only added to a notification the user hasn't read yet and was updated a moment ago (a chat that keeps going,
     * more jobs for you), so the app updates its list quietly and the phone doesn't buzz again.
     */
    public record NotificationCreated(Long notificationId, Long userId, NotificationType type, Map<String, Object> payload,
                                      boolean repeat) {
        public NotificationCreated(Long notificationId, Long userId, NotificationType type, Map<String, Object> payload) {
            this(notificationId, userId, type, payload, false);
        }
    }

    /** A grouped notification updated again within this time stays quiet (no new push, banner or email). */
    static final java.time.Duration QUIET_FOR = java.time.Duration.ofMinutes(30);

    /** Payload key for the page a grouped notification opens once it covers more than one thing. */
    static final String LINK_WHEN_MANY = "linkWhenMany";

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
            NotificationType.INTERVIEW_CONFIRM_NEEDED, NotificationType.INTERVIEW_PREP,
            NotificationType.STILL_PLANNING_TO_REFER, NotificationType.ANY_NEWS_FROM_HR,
            NotificationType.REFERRAL_TIME_EXTENDED, NotificationType.HR_WAIT_EXTENDED,
            NotificationType.STATUS_CHECK, NotificationType.STATUS_CHECK_REMINDER);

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
        Instant now = Instant.now(clock);
        boolean repeat = n != null && n.getCreatedAt() != null && n.getCreatedAt().isAfter(now.minus(QUIET_FOR));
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
        Object many = full.remove(LINK_WHEN_MANY);
        if (many != null && count > 1) {
            full.put("link", many);
            full.put("variant", "MANY"); // "New opportunities for you (3)" instead of only the latest
        }
        try {
            n.setPayloadJson(mapper.writeValueAsString(full));
        } catch (JsonProcessingException e) {
            throw new IllegalStateException(e);
        }
        n.setCreatedAt(now);
        repo.save(n);
        events.publishEvent(new NotificationCreated(n.getId(), userId, type, full, repeat));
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

    /**
     * New jobs for many people at once: one notification per person and kind while unread ("New opportunities
     * for you (3)"), opening the newest job, or the job list ([linkWhenMany]) once there are several.
     */
    @Transactional
    public void notifyAllGrouped(Collection<Long> userIds, NotificationType type, Map<String, Object> payload, String linkWhenMany) {
        Map<String, Object> p = new HashMap<>(payload);
        p.put(LINK_WHEN_MANY, linkWhenMany);
        userIds.forEach(id -> notifyGrouped(id, type, "jobs:" + type.name(), p));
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
