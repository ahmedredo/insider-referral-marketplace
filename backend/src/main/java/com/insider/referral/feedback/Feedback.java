package com.insider.referral.feedback;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/** "Report a problem" / "Suggest an improvement" from the app's settings. Admins read it, reply and close it. */
@Entity
@Table(name = "feedback")
@Getter @Setter @NoArgsConstructor
public class Feedback {
    public enum Kind { PROBLEM, SUGGESTION, OTHER }

    public enum Status { OPEN, DONE }

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private Long userId;
    @Enumerated(EnumType.STRING)
    private Kind kind;
    private String message;
    private Long screenshotFileId;
    /** ios, android or web: where it was sent from. */
    private String platform;
    @Enumerated(EnumType.STRING)
    private Status status = Status.OPEN;
    private String reply;
    private Long repliedBy;
    private Instant createdAt;
    private Instant closedAt;
    /** When the person saw the reply (opened their messages); null while it is new for them. */
    private Instant replySeenAt;
}
