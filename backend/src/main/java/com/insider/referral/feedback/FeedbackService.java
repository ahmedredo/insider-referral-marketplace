package com.insider.referral.feedback;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Set;

import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.file.FileService;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;

/** Problems and suggestions people send from the app's settings; admins reply (the reply reaches them as an alert). */
@Service
public class FeedbackService {
    public record SendFeedback(Feedback.Kind kind, String message, Long screenshotFileId, String platform) {}

    public record Reply(String reply) {}

    public record FeedbackDto(Long id, Feedback.Kind kind, String message, Long screenshotFileId, String platform,
                              Feedback.Status status, String reply, Instant createdAt, Instant closedAt,
                              /** A reply the person hasn't seen yet. */
                              boolean replyNew) {}

    /** The admin list: who sent it, so the admin can look them up. */
    public record AdminFeedbackDto(FeedbackDto feedback, Long userId, String username, String email) {}

    /** The app's "Your messages" page: the reply alert opens it. */
    static final String MY_MESSAGES_LINK = "/settings/messages";
    static final int MAX_MESSAGE = 4000;
    static final int MAX_REPLY = 2000;
    private static final Set<String> PLATFORMS = Set.of("ios", "android", "web");

    private final FeedbackRepository repo;
    private final FileService files;
    private final UserRepository users;
    private final NotificationService notifications;
    private final RateLimiter rateLimiter;
    private final Clock clock;

    public FeedbackService(FeedbackRepository repo, FileService files, UserRepository users,
                           NotificationService notifications, RateLimiter rateLimiter, Clock clock) {
        this.repo = repo;
        this.files = files;
        this.users = users;
        this.notifications = notifications;
        this.rateLimiter = rateLimiter;
        this.clock = clock;
    }

    @Transactional
    public FeedbackDto send(Long userId, SendFeedback body) {
        if (body.kind() == null) throw ApiException.badRequest("KIND_REQUIRED", "Pick what it is about");
        String message = body.message() == null ? "" : body.message().trim();
        if (message.isEmpty()) throw ApiException.badRequest("MESSAGE_REQUIRED", "Write your message");
        if (message.length() > MAX_MESSAGE) throw ApiException.badRequest("MESSAGE_TOO_LONG", "At most " + MAX_MESSAGE + " characters");
        if (body.screenshotFileId() != null) files.requireOwnedAny(body.screenshotFileId(), userId);   // only your own file
        rateLimiter.check("feedback:" + userId, 10, Duration.ofDays(1));
        Feedback f = new Feedback();
        f.setUserId(userId);
        f.setKind(body.kind());
        f.setMessage(message);
        f.setScreenshotFileId(body.screenshotFileId());
        f.setPlatform(body.platform() != null && PLATFORMS.contains(body.platform()) ? body.platform() : null);
        f.setCreatedAt(Instant.now(clock));
        repo.save(f);
        notifications.notifyAdmins(NotificationType.ADMIN_NEW_FEEDBACK,
                Map.of("count", repo.countByStatus(Feedback.Status.OPEN), "kind", body.kind().name(), "link", "/admin/feedback"));
        return toDto(f);
    }

    /** Everything the person sent, newest first, with our replies ("Your messages" in the app). */
    public List<FeedbackDto> mine(Long userId) {
        return repo.findByUserIdOrderByCreatedAtDesc(userId, PageRequest.of(0, 100)).stream().map(FeedbackService::toDto).toList();
    }

    /** They opened their messages: the replies are no longer new. */
    @Transactional
    public void markRepliesSeen(Long userId) {
        Instant now = Instant.now(clock);
        for (Feedback f : repo.findByUserIdAndReplyIsNotNullAndReplySeenAtIsNull(userId)) {
            f.setReplySeenAt(now);
            repo.save(f);
        }
    }

    // ------------------------------------------------------------------ admin

    public List<AdminFeedbackDto> list(Feedback.Status status, int page, int size) {
        return repo.findByStatusOrderByCreatedAtDesc(status, PageRequest.of(page, Math.min(size, 100))).stream().map(f -> {
            User u = users.findById(f.getUserId()).orElse(null);
            return new AdminFeedbackDto(toDto(f), f.getUserId(), u == null ? null : u.getUsername(), u == null ? null : u.getEmail());
        }).toList();
    }

    /** Replies (the person gets it as an alert) and closes it. */
    @Transactional
    public FeedbackDto reply(Long adminId, Long id, Reply body) {
        String reply = body == null || body.reply() == null ? "" : body.reply().trim();
        if (reply.isEmpty()) throw ApiException.badRequest("REPLY_REQUIRED", "Write your reply");
        if (reply.length() > MAX_REPLY) throw ApiException.badRequest("REPLY_TOO_LONG", "At most " + MAX_REPLY + " characters");
        Feedback f = repo.findById(id).orElseThrow(() -> ApiException.notFound("Feedback"));
        if (f.getStatus() != Feedback.Status.OPEN) throw ApiException.conflict("FEEDBACK_CLOSED", "Already done");
        f.setReply(reply);
        f.setRepliedBy(adminId);
        close(f);
        notifications.notify(f.getUserId(), NotificationType.FEEDBACK_REPLY, Map.of("reply", reply, "feedbackId", f.getId(), "link", MY_MESSAGES_LINK));
        return toDto(f);
    }

    /** Done without a reply (nothing to answer, or it was handled elsewhere). */
    @Transactional
    public FeedbackDto markDone(Long id) {
        Feedback f = repo.findById(id).orElseThrow(() -> ApiException.notFound("Feedback"));
        if (f.getStatus() != Feedback.Status.OPEN) throw ApiException.conflict("FEEDBACK_CLOSED", "Already done");
        close(f);
        return toDto(f);
    }

    private void close(Feedback f) {
        f.setStatus(Feedback.Status.DONE);
        f.setClosedAt(Instant.now(clock));
        repo.save(f);
    }

    static FeedbackDto toDto(Feedback f) {
        return new FeedbackDto(f.getId(), f.getKind(), f.getMessage(), f.getScreenshotFileId(), f.getPlatform(),
                f.getStatus(), f.getReply(), f.getCreatedAt(), f.getClosedAt(), f.getReply() != null && f.getReplySeenAt() == null);
    }
}
