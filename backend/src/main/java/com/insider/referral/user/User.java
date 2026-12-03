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
    /** DELETED: the person deleted their account; personal data is gone and nobody can sign in to it. */
    public enum Status { ACTIVE, BLOCKED, DELETED }
    /** Admin review of the account (name, company, photo, LinkedIn). Business actions need APPROVED. */
    public enum Approval { PENDING, APPROVED, REJECTED }
    /**
     * The LinkedIn step of sign-up, independent of the email step: NOT_ADDED, UNVERIFIED (added, no code asked),
     * PENDING (code sent, waiting for our team), VERIFIED or REJECTED.
     */
    public enum LinkedinStatus { NOT_ADDED, UNVERIFIED, PENDING, VERIFIED, REJECTED }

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
    private String appleSub;
    private String linkedinUrl;
    @Enumerated(EnumType.STRING)
    private LinkedinStatus linkedinStatus = LinkedinStatus.NOT_ADDED;

    @Enumerated(EnumType.STRING)
    private Status status = Status.ACTIVE;

    /** The app is English only; kept for the existing column. */
    private String locale = "en";
    private Instant createdAt;
    private Instant blockedAt;
    private Instant deletedAt;

    @Enumerated(EnumType.STRING)
    private Approval approvalStatus = Approval.PENDING;
    /** Confirmed from the emailed link (or by Google). Emails go only to confirmed addresses. */
    private boolean emailVerified;
    /** Why it was rejected (an {@link AccountRejectReason} name), shown to the user. */
    private String approvalReason;
    /** The admin's note to the user, optional except for OTHER. */
    private String approvalNote;
    private Instant approvalDecidedAt;
    private Long approvalDecidedBy;
    private String blockedReason;
}
