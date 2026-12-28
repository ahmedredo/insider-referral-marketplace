package com.insider.referral.notification;

import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.security.AuthPrincipal;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;

@RestController
@RequestMapping("/api/v1")
public class NotificationController {
    public record NotificationDto(Long id, NotificationType type, String payloadJson, Instant readAt, Instant createdAt) {
        static NotificationDto of(Notification n, String payloadJson) {
            return new NotificationDto(n.getId(), n.getType(), payloadJson, n.getReadAt(), n.getCreatedAt());
        }
    }

    public record DeviceTokenRequest(@NotBlank String token, @NotNull DeviceToken.Platform platform, String lang) {}

    private final NotificationService notifications;
    private final DeviceTokenRepository devices;
    private final Clock clock;

    public NotificationController(NotificationService notifications, DeviceTokenRepository devices, Clock clock) {
        this.notifications = notifications;
        this.devices = devices;
        this.clock = clock;
    }

    @GetMapping("/notifications")
    public List<NotificationDto> list(@AuthenticationPrincipal AuthPrincipal me,
                                      @RequestParam(defaultValue = "0") int page,
                                      @RequestParam(defaultValue = "30") int size,
                                      @RequestParam(defaultValue = "false") boolean withoutChat) {
        List<Notification> list = notifications.list(me.id(), page, size, withoutChat);
        List<String> payloads = notifications.payloadsToShow(list); // older request alerts get their job and company
        return java.util.stream.IntStream.range(0, list.size()).mapToObj(i -> NotificationDto.of(list.get(i), payloads.get(i))).toList();
    }

    @GetMapping("/notifications/unread-count")
    public Map<String, Long> unread(@AuthenticationPrincipal AuthPrincipal me, @RequestParam(defaultValue = "false") boolean withoutChat) {
        return Map.of("count", notifications.unreadCount(me.id(), withoutChat));
    }

    @PostMapping("/notifications/{id}/read")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void read(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        notifications.markRead(me.id(), id);
    }

    @PostMapping("/notifications/read-all")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void readAll(@AuthenticationPrincipal AuthPrincipal me) {
        notifications.markAllRead(me.id());
    }

    /** Mobile apps register their FCM token after login, and again when the person changes the app's language. */
    @PostMapping("/devices")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    @Transactional
    public void registerDevice(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody DeviceTokenRequest body) {
        DeviceToken t = devices.findByToken(body.token()).orElseGet(DeviceToken::new);
        t.setToken(body.token());
        t.setUserId(me.id()); // a token moves to whoever logged in last on that device
        t.setPlatform(body.platform());
        t.setLang(DeviceToken.Lang.of(body.lang()));
        if (t.getCreatedAt() == null) t.setCreatedAt(Instant.now(clock));
        devices.save(t);
    }

    @DeleteMapping("/devices/{token}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    @Transactional
    public void unregisterDevice(@AuthenticationPrincipal AuthPrincipal me, @PathVariable String token) {
        devices.deleteByTokenAndUserId(token, me.id());
    }
}
