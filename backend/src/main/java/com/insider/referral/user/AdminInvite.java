package com.insider.referral.user;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/** An email an admin added as a new admin; it becomes ADMIN on its next Google sign-in. */
@Entity
@Table(name = "admin_invites")
@Getter @Setter @NoArgsConstructor
public class AdminInvite {
    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private String email;
    /** The admin who added it. */
    private Long invitedBy;
    private Instant createdAt;
    private Instant acceptedAt;
    /** The admin account the invite became. */
    private Long acceptedUserId;
}
