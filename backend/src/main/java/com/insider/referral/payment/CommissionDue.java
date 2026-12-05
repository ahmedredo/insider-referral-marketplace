package com.insider.referral.payment;

import java.math.BigDecimal;
import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/**
 * Direct mode: the referrer owes the platform its cut (spec 8). PENDING -> PROOF_UPLOADED -> CONFIRMED, or
 * PROOF_UPLOADED -> PROOF_REJECTED (the admin found a problem) -> PROOF_UPLOADED again with a new proof.
 */
@Entity
@Table(name = "commission_dues")
@Getter @Setter @NoArgsConstructor
public class CommissionDue {
    public enum Status { PENDING, PROOF_UPLOADED, PROOF_REJECTED, CONFIRMED }

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private Long referrerId;
    private Long paymentId;
    private BigDecimal amount;
    @Enumerated(EnumType.STRING)
    private Status status;
    private Instant dueAt;
    private Long proofFileId;
    private Long confirmedBy;
    private Instant confirmedAt;
    private boolean overdueNotified;
    private String rejectReason;
    private Instant rejectedAt;
    private Instant createdAt;
}
