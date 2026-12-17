package com.insider.referral.chat;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Comparator;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Function;
import java.util.stream.Collectors;

import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.scheduling.annotation.Async;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.file.FileService;
import com.insider.referral.file.StoredFile;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.request.ActorType;
import com.insider.referral.request.ReferralRequest;
import com.insider.referral.request.ReferralRequestRepository;
import com.insider.referral.request.ReferralRequestService;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.request.RequestDtos.RequestView;
import com.insider.referral.request.RequestPresenter;
import com.insider.referral.request.RequestStatus;

/**
 * Spec 6.5: 1:1 chat per request. Opens once the referrer opens the request to review it (so they can ask
 * questions or say "apply on the company site first" before deciding), writable while the request is live,
 * readable forever after. The referrer writes first: until they do, the job seeker can't send anything.
 * Messages are masked before storage; the other side gets them over WebSocket at /user/queue/chat.
 * Sender identity is expressed as a role, never a user id.
 *
 * <p>Also: an inbox of conversations with unread counts, read positions ("seen"), one grouped notification
 * per conversation, a typing signal, and editing (15 minutes) or deleting your own messages. Edited and
 * deleted text is kept for admins, who handle disputes.
 */
@Service
public class ChatService {
    /** Statuses in which both parties can still write. */
    static final Duration EDIT_WINDOW = Duration.ofMinutes(15);

    /**
     * {@code seen}: for your own messages, whether the other party has read it. {@code originalBody}: only for
     * admins, the text as first sent when it was later edited or deleted.
     */
    public record ChatMessageDto(Long id, Long requestId, ActorType senderRole, boolean mine, String body,
                                 Long attachmentFileId, Instant createdAt, Instant editedAt, boolean deleted,
                                 boolean seen, String originalBody) {}

    public record SendMessage(String body, Long attachmentFileId) {}

    public record EditMessage(String body) {}

    public record MarkRead(Long lastMessageId) {}

    /** One row of the inbox. {@code side}: whether you are the job seeker or the referrer in it. */
    public record ChatSummary(RequestView request, ChatMessageDto lastMessage, long unread, boolean writable, ActorType side) {}

    /** Pushed to the other party when someone reads their messages. */
    public record ReadReceipt(Long requestId, Long lastReadId) {}

    /** Pushed to the other party while someone types. */
    public record Typing(Long requestId, ActorType role) {}

    record ChatMessageSent(Long recipientId, ChatMessageDto forRecipient) {}

    record ReadReceiptSent(Long recipientId, ReadReceipt receipt) {}

    /** The admin view of a new / edited / deleted message, for admins following the chat (dispute page). */
    record AdminChatSent(ChatMessageDto adminView) {}

    /** Admin-only live feed of every chat (StompAccessInterceptor lets only admins subscribe). */
    public static final String ADMIN_CHAT_TOPIC = "/topic/admin/chat";

    private final ChatMessageRepository messages;
    private final ReferralRequestService requests;
    private final ReferralRequestRepository requestRepo;
    private final RequestPresenter presenter;
    private final FileService files;
    private final NotificationService notifications;
    private final ApplicationEventPublisher events;
    private final SimpMessagingTemplate ws;
    private final RateLimiter rateLimiter;
    private final Clock clock;
    private final com.insider.referral.request.ChatWindow chatWindow;

    public ChatService(ChatMessageRepository messages, ReferralRequestService requests, ReferralRequestRepository requestRepo,
                       RequestPresenter presenter, FileService files, NotificationService notifications,
                       ApplicationEventPublisher events, SimpMessagingTemplate ws, RateLimiter rateLimiter, Clock clock,
                       com.insider.referral.request.ChatWindow chatWindow) {
        this.chatWindow = chatWindow;
        this.messages = messages;
        this.requests = requests;
        this.requestRepo = requestRepo;
        this.presenter = presenter;
        this.files = files;
        this.notifications = notifications;
        this.events = events;
        this.ws = ws;
        this.rateLimiter = rateLimiter;
        this.clock = clock;
    }

    // ------------------------------------------------------------------ sending

    @Transactional
    public ChatMessageDto send(Actor actor, Long requestId, SendMessage body) {
        if (actor.type() == ActorType.SYSTEM) throw ApiException.forbidden("Not allowed");
        boolean admin = actor.type() == ActorType.ADMIN;
        ReferralRequest r = requests.getVisible(requestId, actor);
        // Admins can always write (spec 7: "contact both parties via an admin message"), even after the request ended.
        if (!admin) requireWritable(r);
        if (actor.type() == ActorType.CANDIDATE && r.getChatStartedAt() == null) {
            throw ApiException.conflict("CHAT_WAITING_FOR_REFERRER", "You can reply once the referrer writes to you");
        }
        String text = body.body() == null ? null : body.body().strip();
        if ((text == null || text.isEmpty()) && body.attachmentFileId() == null) {
            throw ApiException.badRequest("EMPTY_MESSAGE", "Write something or attach a file");
        }
        checkLength(text);
        rateLimiter.check("chat:" + actor.userId(), 30, Duration.ofMinutes(1));
        if (body.attachmentFileId() != null) {
            StoredFile f = files.requireOwnedAny(body.attachmentFileId(), actor.userId());
            if (f.getPurpose() != StoredFile.Purpose.CHAT_ATTACHMENT && f.getPurpose() != StoredFile.Purpose.PROOF) {
                throw ApiException.badRequest("UNSUPPORTED_FILE", "Attach an image or PDF uploaded for chat");
            }
        }

        ChatMessage m = new ChatMessage();
        m.setRequestId(requestId);
        m.setSenderId(actor.userId());
        // Admin text is not masked: the platform may legitimately share its own contact details.
        m.setBody(text == null || text.isEmpty() ? null : admin ? text : ContactMasker.mask(text));
        m.setAttachmentFileId(body.attachmentFileId());
        m.setCreatedAt(Instant.now(clock));
        messages.save(m);
        if (actor.type() == ActorType.REFERRER && r.getChatStartedAt() == null) {
            requestRepo.markChatStarted(requestId, m.getCreatedAt());
        }
        // replying means you've read the conversation: move your read position and clear your chat notification
        if (!admin) {
            messages.markRead(requestId, actor.userId(), m.getId(), Instant.now(clock));
            notifications.markGroupRead(actor.userId(), groupKey(requestId));
        }

        List<Long> recipients = switch (actor.type()) {
            case CANDIDATE -> List.of(r.getReferrerId());
            case REFERRER -> List.of(r.getCandidateId());
            default -> List.of(r.getCandidateId(), r.getReferrerId());
        };
        for (Long recipient : recipients) {
            // one notification per conversation while unread ("3 new messages"), cleared when the chat is read
            boolean toReferrer = recipient.equals(r.getReferrerId());
            Map<String, Object> payload = new HashMap<>();
            payload.put("requestId", requestId);
            payload.put("fromPlatform", admin);
            payload.put("link", "/requests/" + requestId + "/chat");
            payload.put("variant", admin ? "PLATFORM" : toReferrer ? "REFERRER" : "SEEKER");
            if (toReferrer) {
                // A referrer hears about messages once: while any message from a job seeker is still unread, more
                // messages (from them or other job seekers) only update the lists. All of them share one entry in
                // the phone's notification list.
                payload.put("collapse", "chat-referrer");
                boolean unreadBefore = messages.unreadTotal(recipient, false) > 1; // this message is already counted
                notifications.notifyGrouped(recipient, NotificationType.NEW_CHAT_MESSAGE, groupKey(requestId), payload,
                        SEEKER_CHAT_QUIET_FOR, unreadBefore);
            } else {
                // The job seeker hears about every message; several within a minute buzz once.
                notifications.notifyGrouped(recipient, NotificationType.NEW_CHAT_MESSAGE, groupKey(requestId), payload,
                        SEEKER_CHAT_QUIET_FOR, false);
            }
            events.publishEvent(new ChatMessageSent(recipient, toDto(m, r, recipient, 0)));
        }
        events.publishEvent(new AdminChatSent(toDto(m, r, null, 0, true)));
        return toDto(m, r, actor.userId(), 0);
    }

    // ------------------------------------------------------------------ edit / delete

    /** Your own message, within 15 minutes, while the chat is open. Re-masked; the first version is kept for admins. */
    @Transactional
    public ChatMessageDto edit(Actor actor, Long requestId, Long messageId, EditMessage body) {
        boolean admin = actor.type() == ActorType.ADMIN;
        ReferralRequest r = requests.getVisible(requestId, actor);
        ChatMessage m = ownMessage(actor, requestId, messageId);
        if (!admin) {
            requireWritable(r);
            if (m.getCreatedAt().plus(EDIT_WINDOW).isBefore(Instant.now(clock))) {
                throw ApiException.conflict("EDIT_WINDOW_PASSED", "Messages can be edited for 15 minutes after sending");
            }
        }
        String text = body.body() == null ? "" : body.body().strip();
        if (text.isEmpty()) throw ApiException.badRequest("EMPTY_MESSAGE", "Write something, or delete the message");
        checkLength(text);
        if (m.getOriginalBody() == null) m.setOriginalBody(m.getBody());
        m.setBody(admin ? text : ContactMasker.mask(text));
        m.setEditedAt(Instant.now(clock));
        broadcast(m, r);
        return toDto(m, r, actor.userId(), 0);
    }

    /** Your own message, while the chat is open. The parties see "message deleted"; admins still see it. */
    @Transactional
    public ChatMessageDto delete(Actor actor, Long requestId, Long messageId) {
        boolean admin = actor.type() == ActorType.ADMIN;
        ReferralRequest r = requests.getVisible(requestId, actor);
        ChatMessage m = ownMessage(actor, requestId, messageId);
        if (!admin) requireWritable(r);
        if (m.getOriginalBody() == null) m.setOriginalBody(m.getBody());
        m.setDeletedAt(Instant.now(clock));
        broadcast(m, r);
        return toDto(m, r, actor.userId(), 0);
    }

    private ChatMessage ownMessage(Actor actor, Long requestId, Long messageId) {
        ChatMessage m = messages.findByIdAndRequestId(messageId, requestId).orElseThrow(() -> ApiException.notFound("Message"));
        if (!m.getSenderId().equals(actor.userId())) {
            throw new ApiException(HttpStatus.FORBIDDEN, "NOT_YOUR_MESSAGE", "You can only change your own messages");
        }
        if (m.getDeletedAt() != null) throw ApiException.conflict("MESSAGE_DELETED", "This message was deleted");
        return m;
    }

    /** Both parties (all their open tabs) and admins following the chat get the updated message. */
    private void broadcast(ChatMessage m, ReferralRequest r) {
        for (Long user : List.of(r.getCandidateId(), r.getReferrerId())) {
            events.publishEvent(new ChatMessageSent(user, toDto(m, r, user, 0)));
        }
        events.publishEvent(new AdminChatSent(toDto(m, r, null, 0, true)));
    }

    // ------------------------------------------------------------------ reading

    /** Readable by both parties once the referrer opened the request (forever after), and by admins (disputes). */
    public List<ChatMessageDto> list(Actor actor, Long requestId, Long afterId) {
        ReferralRequest r = requests.getVisible(requestId, actor);
        if (actor.type() != ActorType.ADMIN && r.getStatus() == RequestStatus.REQUESTED) {
            throw ApiException.conflict("CHAT_NOT_OPEN", "Chat opens when the referrer opens the request");
        }
        List<ChatMessage> list = afterId == null
                ? messages.findByRequestIdOrderByCreatedAtAscIdAsc(requestId)
                : messages.findAfter(requestId, afterId);
        long otherRead = otherPartyRead(r, actor);
        boolean admin = actor.type() == ActorType.ADMIN;
        return list.stream().map(m -> toDto(m, r, actor.userId(), otherRead, admin)).toList();
    }

    /**
     * Records that the caller has read the chat up to {@code lastMessageId} (or to the end), clears the grouped
     * notification for it, and tells the other party (their messages now show "seen").
     */
    @Transactional
    public ReadReceipt markRead(Actor actor, Long requestId, Long lastMessageId) {
        ReferralRequest r = requests.getVisible(requestId, actor);
        if (actor.type() != ActorType.CANDIDATE && actor.type() != ActorType.REFERRER) {
            return new ReadReceipt(requestId, 0L);   // admins don't leave read marks
        }
        Long max = messages.maxId(requestId);
        if (max == null) return new ReadReceipt(requestId, 0L);
        long upTo = lastMessageId == null ? max : Math.min(lastMessageId, max);
        messages.markRead(requestId, actor.userId(), upTo, Instant.now(clock));
        notifications.markGroupRead(actor.userId(), groupKey(requestId));
        long now = messages.lastRead(requestId, actor.userId());
        Long other = actor.type() == ActorType.CANDIDATE ? r.getReferrerId() : r.getCandidateId();
        ReadReceipt receipt = new ReadReceipt(requestId, now);
        events.publishEvent(new ReadReceiptSent(other, receipt));
        return receipt;
    }

    // ------------------------------------------------------------------ inbox

    /**
     * The caller's conversations on the side they act as (candidate or referrer), newest activity first:
     * every request whose chat has opened, with its last message and unread count.
     */
    /** Conversations across all the caller's sides (job seeker and/or referrer), newest activity first. */
    public List<ChatSummary> inbox(Long userId, List<Actor> sides) {
        return sides.stream().flatMap(a -> inbox(a).stream())
                .sorted(Comparator.comparing((ChatSummary s) -> s.lastMessage() != null ? s.lastMessage().createdAt() : s.request().createdAt())
                        .reversed())
                .toList();
    }

    public List<ChatSummary> inbox(Actor actor) {
        List<ReferralRequest> list = switch (actor.type()) {
            case CANDIDATE -> requestRepo.findByCandidateIdOrderByCreatedAtDesc(actor.userId(), PageRequest.of(0, 200)).getContent();
            case REFERRER -> requestRepo.findByReferrerIdOrderByCreatedAtDesc(actor.userId(), PageRequest.of(0, 200)).getContent();
            default -> throw ApiException.forbidden("Only candidates and referrers have an inbox");
        };
        list = list.stream().filter(r -> r.getStatus() != RequestStatus.REQUESTED).toList();
        if (list.isEmpty()) return List.of();
        List<Long> ids = list.stream().map(ReferralRequest::getId).toList();

        Map<Long, ChatMessage> last = messages.lastMessages(ids).stream()
                .collect(Collectors.toMap(ChatMessage::getRequestId, Function.identity()));
        Map<Long, Long> unread = new HashMap<>();
        for (Object[] row : messages.unreadByRequest(ids, actor.userId())) {
            unread.put(((Number) row[0]).longValue(), ((Number) row[1]).longValue());
        }
        return list.stream()
                .map(r -> {
                    ChatMessage m = last.get(r.getId());
                    ChatMessageDto dto = m == null ? null : toDto(m, r, actor.userId(), otherPartyRead(r, actor));
                    return new ChatSummary(presenter.present(r, actor), dto, unread.getOrDefault(r.getId(), 0L),
                            canWrite(r, actor), actor.type());
                })
                .sorted(Comparator.comparing((ChatSummary s) -> s.lastMessage() != null ? s.lastMessage().createdAt() : s.request().createdAt())
                        .reversed())
                .toList();
    }

    /** Total unread chat messages on the side the caller acts as (for the badge in the top bar). */
    public long unreadTotal(Actor actor) {
        return switch (actor.type()) {
            case CANDIDATE -> messages.unreadTotal(actor.userId(), true);
            case REFERRER -> messages.unreadTotal(actor.userId(), false);
            default -> 0L;
        };
    }

    // ------------------------------------------------------------------ typing

    /** "Is typing…" for the other party. Silently ignored when not allowed (it's only a hint). */
    public void typing(Actor actor, Long requestId) {
        if (actor.type() != ActorType.CANDIDATE && actor.type() != ActorType.REFERRER) return;
        ReferralRequest r;
        try {
            r = requests.getVisible(requestId, actor);
        } catch (ApiException e) {
            return;
        }
        if (!canWrite(r, actor)) return;
        Long other = actor.type() == ActorType.CANDIDATE ? r.getReferrerId() : r.getCandidateId();
        ws.convertAndSendToUser(String.valueOf(other), "/queue/chat-typing", new Typing(requestId, actor.type()));
    }

    // ------------------------------------------------------------------ helpers

    /** The request is live and, for the job seeker, the referrer has written first. */
    private boolean canWrite(ReferralRequest r, Actor actor) {
        return chatWindow.writable(r) && (actor.type() != ActorType.CANDIDATE || r.getChatStartedAt() != null);
    }

    private void requireWritable(ReferralRequest r) {
        if (!chatWindow.writable(r)) {
            throw ApiException.conflict("CHAT_CLOSED", "This chat is closed");
        }
    }

    private static void checkLength(String text) {
        if (text != null && text.length() > 4000) throw ApiException.badRequest("MESSAGE_TOO_LONG", "Message too long");
    }

    private long otherPartyRead(ReferralRequest r, Actor viewer) {
        return switch (viewer.type()) {
            case CANDIDATE -> messages.lastRead(r.getId(), r.getReferrerId());
            case REFERRER -> messages.lastRead(r.getId(), r.getCandidateId());
            default -> 0L;
        };
    }

    static String groupKey(Long requestId) { return "chat:" + requestId; }

    /** Messages to the job seeker this soon after the last one they haven't read yet don't buzz again. */
    static final java.time.Duration SEEKER_CHAT_QUIET_FOR = java.time.Duration.ofMinutes(1);

    private static ChatMessageDto toDto(ChatMessage m, ReferralRequest r, Long viewerId, long otherRead) {
        return toDto(m, r, viewerId, otherRead, false);
    }

    private static ChatMessageDto toDto(ChatMessage m, ReferralRequest r, Long viewerId, long otherRead, boolean admin) {
        ActorType role = m.getSenderId().equals(r.getCandidateId()) ? ActorType.CANDIDATE
                : m.getSenderId().equals(r.getReferrerId()) ? ActorType.REFERRER : ActorType.ADMIN;
        boolean mine = m.getSenderId().equals(viewerId);
        boolean deleted = m.getDeletedAt() != null;
        // parties never get a deleted message's content; admins see everything, including the first version
        String body = deleted && !admin ? null : m.getBody();
        Long attachment = deleted && !admin ? null : m.getAttachmentFileId();
        return new ChatMessageDto(m.getId(), m.getRequestId(), role, mine, body, attachment, m.getCreatedAt(),
                m.getEditedAt(), deleted, mine && m.getId() <= otherRead, admin ? m.getOriginalBody() : null);
    }

    @Async
    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT)
    public void deliver(ChatMessageSent e) {
        ws.convertAndSendToUser(String.valueOf(e.recipientId()), "/queue/chat", e.forRecipient());
    }

    @Async
    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT)
    public void deliverToAdmins(AdminChatSent e) {
        ws.convertAndSend(ADMIN_CHAT_TOPIC, e.adminView());
    }

    @Async
    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT)
    public void deliverReceipt(ReadReceiptSent e) {
        ws.convertAndSendToUser(String.valueOf(e.recipientId()), "/queue/chat-read", e.receipt());
    }
}
