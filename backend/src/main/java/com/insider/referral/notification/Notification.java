package com.insider.referral.notification;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

@Entity
@Table(name = "notifications")
@Getter @Setter @NoArgsConstructor
public class Notification {
    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private Long userId;
    @Enumerated(EnumType.STRING)
    private NotificationType type;
    private String payloadJson;
    private Instant readAt;
    private Instant createdAt;
    /** Set for notifications that collapse into one while unread, e.g. "chat:42". */
    private String groupKey;
}
