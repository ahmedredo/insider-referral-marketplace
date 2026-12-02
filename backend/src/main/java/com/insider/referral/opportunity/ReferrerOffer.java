package com.insider.referral.opportunity;

import java.math.BigDecimal;
import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/** One referrer's offer to refer for an opportunity (one Opportunity -> many offers, spec 4.2). */
@Entity
@Table(name = "referrer_offers")
@Getter @Setter @NoArgsConstructor
public class ReferrerOffer {
    public enum Status { OPEN, FULL, CLEARED, DELETED }
    /**
     * TOTAL: at most {@code capacity} candidates accepted over the offer's life.
     * AT_A_TIME: at most {@code capacity} in progress; marking one as referred frees a spot.
     * Either way, an accepted candidate who drops out before being referred gives the spot back.
     */
    public enum CapacityMode { TOTAL, AT_A_TIME }

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private Long opportunityId;
    private Long referrerId;
    private BigDecimal price;
    private int capacity;
    /** What counts against {@code capacity}: accepted so far (TOTAL), or accepted and not yet referred (AT_A_TIME). */
    private int acceptedCount;
    @Enumerated(EnumType.STRING)
    private CapacityMode capacityMode = CapacityMode.TOTAL;
    @Enumerated(EnumType.STRING)
    private Status status = Status.OPEN;
    private Instant createdAt;

    public int remaining() { return Math.max(0, capacity - acceptedCount); }

    /** Keeps OPEN/FULL in step with capacity (spec 6.1: auto-close at capacity). */
    public void syncCapacityStatus() {
        if (status == Status.OPEN && acceptedCount >= capacity) status = Status.FULL;
        else if (status == Status.FULL && acceptedCount < capacity) status = Status.OPEN;
    }
}
