package com.insider.referral.opportunity;

import java.math.BigDecimal;
import java.time.Instant;

import com.insider.referral.profile.PublicReferrerView;
import com.insider.referral.taxonomy.TaxonomyService.Label;

import jakarta.validation.constraints.*;

public final class OpportunityDtos {
    private OpportunityDtos() {}

    public record CreateOpportunity(
            @NotBlank @Size(max = 255) String title,
            @Size(max = 1024) @Pattern(regexp = "^https?://.+", message = "must be a URL") String jobLink,
            @Size(max = 255) String jobExternalId,
            /** Profession: a specialization code from GET /taxonomy, e.g. "mechanical-engineering". */
            @NotBlank @Size(max = 80) String specialization,
            /** Employer's industry code; defaults to the company's. */
            @Size(max = 64) String industry,
            @Size(max = 15) java.util.List<@Size(max = 40) String> skills,
            @Pattern(regexp = "INTERN|JUNIOR|MID|SENIOR|LEAD|MANAGER|DIRECTOR|EXECUTIVE") String seniority,
            @Size(max = 128) String location,
            @Size(max = 10000) String description,
            @DecimalMin("1") @DecimalMax("100000") BigDecimal price,
            @NotNull @Min(1) @Max(500) Integer capacity,
            /** TOTAL (default): stop after {@code capacity} candidates; AT_A_TIME: that many in progress at once. */
            ReferrerOffer.CapacityMode capacityMode,
            /** Internal role: not publicly posted, so the job link is optional. Public roles need the link. */
            Boolean internal,
            @Pattern(regexp = "FULL_TIME|PART_TIME|CONTRACT|INTERNSHIP") String employmentType,
            @Pattern(regexp = "ONSITE|HYBRID|REMOTE") String workMode,
            java.time.LocalDate applicationDeadline) {}

    public record JoinOpportunity(@DecimalMin("1") @DecimalMax("100000") BigDecimal price,
                                  @NotNull @Min(1) @Max(500) Integer capacity, ReferrerOffer.CapacityMode capacityMode) {}

    public record UpdateOffer(@DecimalMin("1") @DecimalMax("100000") BigDecimal price,
                              @Min(1) @Max(500) Integer capacity, ReferrerOffer.CapacityMode capacityMode) {}

    public record OpportunityDto(Long id, Long companyId, String companyName, String title, String jobLink,
                                 String jobExternalId, Label field, Label specialization, Label industry,
                                 java.util.List<String> skills, String seniority, String location,
                                 String description, boolean internal, String employmentType, String workMode,
                                 java.time.LocalDate applicationDeadline, boolean deadlinePassed,
                                 Opportunity.Status status, long openOffers, Instant createdAt) {}

    /** A referrer card on the opportunity page (spec 4.3). Identified by offer id, never by user id. */
    /** remainingCapacity: spots open now (AT_A_TIME: until some in progress are referred). */
    public record OfferCard(Long offerId, BigDecimal price, int capacity, int remainingCapacity,
                            ReferrerOffer.Status status, ReferrerOffer.CapacityMode capacityMode, PublicReferrerView referrer) {}

    /** The referrer's own offer list. */
    /**
     * After a referrer withdraws (or finishes): {@code postRemoved} when nobody else refers on the post any more;
     * otherwise {@code othersReferring} colleagues still do and the post stays ({@code handedOver}: it now belongs to one of them).
     */
    public record WithdrawResult(boolean postRemoved, int othersReferring, boolean handedOver) {}

    /** {@code othersReferring}: colleagues still taking requests on the same post (it stays if you withdraw). */
    public record MyOffer(Long offerId, OpportunityDto opportunity, BigDecimal price, int capacity, int othersReferring,
                          int acceptedCount, ReferrerOffer.CapacityMode capacityMode, ReferrerOffer.Status status, Instant createdAt) {}
}
