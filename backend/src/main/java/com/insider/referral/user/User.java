package com.insider.referral.user;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

@Entity
@Table(name = "users")
@Getter @Setter @NoArgsConstructor
public class User {
    public enum Status { ACTIVE, BLOCKED }

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Enumerated(EnumType.STRING)
    private Role role;

    /** Sign-in name: lowercase, unique (see {@link Normalizers#username}). */
    private String username;

    /** Only Google accounts have one (it links the Google identity); password accounts sign in by username. */
    private String email;
    private String passwordHash;
    private String googleSub;
    private String linkedinUrl;

    @Enumerated(EnumType.STRING)
    private Status status = Status.ACTIVE;

    private String locale = "ar";
    private Instant createdAt;
    private Instant blockedAt;
    private String blockedReason;
}
