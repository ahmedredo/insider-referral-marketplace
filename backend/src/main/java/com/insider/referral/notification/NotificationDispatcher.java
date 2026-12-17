package com.insider.referral.notification;

import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.mail.javamail.MimeMessageHelper;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.scheduling.annotation.Async;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;

import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;

import jakarta.mail.internet.MimeMessage;

/** Fans a persisted notification out to WebSocket, FCM push and email after the transaction commits. */
@Component
public class NotificationDispatcher {
    private static final Logger log = LoggerFactory.getLogger(NotificationDispatcher.class);

    private final SimpMessagingTemplate ws;
    private final ObjectProvider<JavaMailSender> mail;
    private final PushSender push;
    private final DeviceTokenRepository devices;
    private final UserRepository users;
    private final NotificationRepository notifications;
    private final boolean mailEnabled;
    private final String mailFrom;
    private final String webBaseUrl;

    public NotificationDispatcher(SimpMessagingTemplate ws, ObjectProvider<JavaMailSender> mail, PushSender push,
                                  DeviceTokenRepository devices, UserRepository users, NotificationRepository notifications,
                                  @Value("${app.mail.enabled:false}") boolean mailEnabled,
                                  @Value("${app.mail.from:no-reply@insider-referral.local}") String mailFrom,
                                  @Value("${app.web.base-url:http://localhost:4200}") String webBaseUrl) {
        this.ws = ws;
        this.mail = mail;
        this.push = push;
        this.devices = devices;
        this.users = users;
        this.notifications = notifications;
        this.mailEnabled = mailEnabled;
        this.mailFrom = mailFrom;
        this.webBaseUrl = webBaseUrl.replaceAll("/+$", "");
    }

    @Async
    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT, fallbackExecution = true)
    public void dispatch(NotificationService.NotificationCreated e) {
        Map<String, Object> msg = new HashMap<>(e.payload());
        msg.put("id", e.notificationId());
        msg.put("type", e.type().name());
        // the app and website refresh their lists either way; a repeat shows no banner
        if (e.repeat()) msg.put("repeat", true);
        try {
            ws.convertAndSendToUser(String.valueOf(e.userId()), "/queue/notifications", msg);
        } catch (RuntimeException ex) {
            log.warn("WebSocket delivery failed for user {}", e.userId(), ex);
        }

        User user = users.findById(e.userId()).orElse(null);
        if (user == null) return;
        Object link = e.payload().get("link");

        String title = NotificationTexts.title(e.type(), e.payload());
        String body = NotificationTexts.body(e.type(), e.payload());
        Map<String, String> data = new HashMap<>();
        data.put("type", e.type().name());
        data.put("notificationId", String.valueOf(e.notificationId()));
        if (link != null) data.put("link", link.toString());
        Object collapse = e.payload().get("collapse");
        if (collapse != null) data.put("collapse", collapse.toString());
        // the number on the app icon: everything still unread (alerts, and chats with unread messages)
        data.put("badge", String.valueOf(notifications.countByUserIdAndReadAtIsNull(e.userId())));
        // one buzz per thing until it's read: more chat messages or job alerts a moment later only update it
        if (e.repeat()) return;
        devices.findByUserId(e.userId()).forEach(d -> {
            try {
                push.send(d.getToken(), title, body, data);
            } catch (PushSender.InvalidTokenException ex) {
                devices.delete(d); // app uninstalled or token rotated
            } catch (RuntimeException ex) {
                log.warn("Push failed for device {}", d.getId(), ex);
            }
        });

        // Email: none today (NotificationChannels.EMAIL is empty), everything comes to the phone and the app. Kept so a
        // type can be switched back on; only confirmed addresses (a typo must not send someone else our emails).
        if (mailEnabled && NotificationChannels.emails(e.type()) && user.isEmailVerified() && user.getEmail() != null
                && !user.getEmail().isBlank()) {
            JavaMailSender sender = mail.getIfAvailable();
            if (sender == null) return;
            String url = link == null ? null : webBaseUrl + link;
            try {
                MimeMessage m = sender.createMimeMessage();
                MimeMessageHelper h = new MimeMessageHelper(m, true, StandardCharsets.UTF_8.name());
                h.setFrom(mailFrom);
                h.setTo(user.getEmail());
                h.setSubject(EmailTemplates.subject(e.type()));
                h.setText(EmailTemplates.text(e.type(), e.payload(), url), EmailTemplates.html(e.type(), e.payload(), url));
                sender.send(m);
            } catch (Exception ex) {
                log.warn("Email failed for user {}", e.userId(), ex);
            }
        }
    }

    /** Something was read: update the number on the iPhone app icon (Android counts its own notifications). */
    @Async
    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT, fallbackExecution = true)
    public void unreadChanged(NotificationService.UnreadChanged e) {
        int badge = (int) notifications.countByUserIdAndReadAtIsNull(e.userId());
        devices.findByUserId(e.userId()).stream().filter(d -> d.getPlatform() == DeviceToken.Platform.IOS).forEach(d -> {
            try {
                push.sendBadge(d.getToken(), badge);
            } catch (PushSender.InvalidTokenException ex) {
                devices.delete(d);
            } catch (RuntimeException ex) {
                log.warn("Badge update failed for device {}", d.getId(), ex);
            }
        });
    }
}
