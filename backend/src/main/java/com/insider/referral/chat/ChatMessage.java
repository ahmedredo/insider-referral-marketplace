package com.insider.referral.chat;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/** Body is stored already masked: contact details never reach the database. */
@Entity
@Table(name = "chat_messages")
@Getter @Setter @NoArgsConstructor
public class ChatMessage {
    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private Long requestId;
    private Long senderId;
    private String body;
    private Long attachmentFileId;
    private Instant createdAt;
    private Instant editedAt;
    /** Deleted for the parties; admins still see the text and attachment (disputes). */
    private Instant deletedAt;
    /** The text as first sent, kept when the message is edited or deleted. Shown to admins only. */
    private String originalBody;
}
