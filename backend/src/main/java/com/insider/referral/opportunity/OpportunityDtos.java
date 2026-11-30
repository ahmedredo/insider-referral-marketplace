package com.insider.referral.opportunity;

import java.math.BigDecimal;
import java.time.Instant;

import com.insider.referral.profile.PublicReferrerView;

import jakarta.validation.constraints.*;

public final class OpportunityDtos {
    private OpportunityDtos() {}

    public record CreateOpportunity(
            @NotBlank @Size(max = 255) String title,
            @Size(max = 1024) @Pattern(regexp = "^https?://.+", message = "must be a URL") String jobLink,
            @Size(max = 255) String jobExternalId,
            @NotBlank @Size(max = 64) String roleCategory,
            @Size(max = 32) String seniority,
            @Size(max = 128) String location,
            @Size(max = 10000) String description,
            @DecimalMin("1") @DecimalMax("100000") BigDecimal price,
            @NotNull @Min(1) @Max(500) Integer capacity,
            /** Internal role: not publicly posted (referral only). The job link is optional for every post. */
            Boolean internal,
            @Pattern(regexp = "FULL_TIME|PART_TIME|CONTRACT|INTERNSHIP") String employmentType,
            @Pattern(regexp = "ONSITE|HYBRID|REMOTE") String workMode,
            java.time.LocalDate applicationDeadline) {}

    public record JoinOpportunity(@DecimalMin("1") @DecimalMax("100000") BigDecimal price,
                                  @NotNull @Min(1) @Max(500) Integer capacity) {}

    public record UpdateOffer(@DecimalMin("1") @DecimalMax("100000") BigDecimal price,
                              @Min(1) @Max(500) Integer capacity) {}

    public record OpportunityDto(Long id, Long companyId, String companyName, String title, String jobLink,
                                 String jobExternalId, String roleCategory, String seniority, String location,
                                 String description, boolean internal, String employmentType, String workMode,
                                 java.time.LocalDate applicationDeadline, boolean deadlinePassed,
                                 Opportunity.Status status, long openOffers, Instant createdAt) {}

    /** A referrer card on the opportunity page (spec 4.3). Identified by offer id, never by user id. */
    public record OfferCard(Long offerId, BigDecimal price, int capacity, int remainingCapacity,
                            ReferrerOffer.Status status, PublicReferrerView referrer) {}

    /** The referrer's own offer list. */
    public record MyOffer(Long offerId, OpportunityDto opportunity, BigDecimal price, int capacity,
                          int acceptedCount, ReferrerOffer.Status status, Instant createdAt) {}
}
