package com.insider.referral.opportunity;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Instant;
import java.util.EnumSet;
import java.util.List;
import java.util.Map;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.AuditService;
import com.insider.referral.company.Company;
import com.insider.referral.company.CompanyRepository;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;
import com.insider.referral.opportunity.OpportunityDtos.*;
import com.insider.referral.profile.CandidateInterestRepository;
import com.insider.referral.profile.Guards;
import com.insider.referral.profile.ReferrerPresenter;
import com.insider.referral.profile.ReferrerProfile;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.request.ReferralRequestService;
import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;

@Service
public class OpportunityService {
    private final OpportunityRepository opportunities;
    private final ReferrerOfferRepository offers;
    private final CompanyRepository companies;
    private final ReferrerProfileRepository referrers;
    private final CandidateInterestRepository interests;
    private final ReferrerPresenter presenter;
    private final ReferralRequestService requestService;
    @org.springframework.beans.factory.annotation.Autowired
    private com.insider.referral.request.ReferralRequestRepository requests;
    /** Unpaid commission blocks posting and joining (the payment module implements it). */
    @org.springframework.beans.factory.annotation.Autowired(required = false)
    private ReferralRequestService.CommissionGate commissionGate;
    private final NotificationService notifications;
    private final SettingsService settings;
    private final AuditService audit;
    private final Guards guards;
    private final Clock clock;
    private final com.insider.referral.taxonomy.TaxonomyService taxonomy;
    private final com.insider.referral.taxonomy.SkillService skills;

    public OpportunityService(OpportunityRepository opportunities, ReferrerOfferRepository offers,
                              CompanyRepository companies, ReferrerProfileRepository referrers,
                              CandidateInterestRepository interests, ReferrerPresenter presenter,
                              ReferralRequestService requestService, NotificationService notifications,
                              SettingsService settings, AuditService audit, Guards guards, Clock clock,
                              com.insider.referral.taxonomy.TaxonomyService taxonomy, com.insider.referral.taxonomy.SkillService skills) {
        this.taxonomy = taxonomy;
        this.skills = skills;
        this.opportunities = opportunities;
        this.offers = offers;
        this.companies = companies;
        this.referrers = referrers;
        this.interests = interests;
        this.presenter = presenter;
        this.requestService = requestService;
        this.notifications = notifications;
        this.settings = settings;
        this.audit = audit;
        this.guards = guards;
        this.clock = clock;
    }

    @Transactional
    public OpportunityDto create(Long referrerId, CreateOpportunity body) {
        ReferrerProfile me = guards.requireVerifiedReferrer(referrerId);
        requireCanPost(me, offerPrice(body.price()));
        String jobLink = blankToNull(body.jobLink());
        boolean internal = Boolean.TRUE.equals(body.internal());
        // a public role needs its job link (it is also how duplicates are found); internal roles have none
        if (!internal && jobLink == null) throw ApiException.badRequest("JOB_LINK_REQUIRED", "Add the job link, or mark the role as internal");
        if (internal) jobLink = null;
        if (body.applicationDeadline() != null && body.applicationDeadline().isBefore(today())) {
            throw ApiException.badRequest("DEADLINE_IN_PAST", "The deadline can't be in the past");
        }

        if (jobLink != null) {
            opportunities.findOpenDuplicate(me.getCompanyId(), jobLink).ifPresent(existing -> {
                throw new ApiException(HttpStatus.CONFLICT, "OPPORTUNITY_EXISTS",
                        "This opportunity already exists — join it as a referrer instead. id=" + existing.getId());
            });
        }

        com.insider.referral.taxonomy.TaxonomyService.Profession profession = taxonomy.profession(body.specialization());
        Long industryId = taxonomy.industryId(body.industry());
        Company company = companies.findById(me.getCompanyId()).orElseThrow();
        if (industryId == null) industryId = company.getIndustryId();          // the company's usual industry
        else if (company.getIndustryId() == null) company.setIndustryId(industryId); // the first post sets it

        Opportunity o = new Opportunity();
        o.setCompanyId(me.getCompanyId()); // always the referrer's own company
        o.setCreatedBy(referrerId);
        o.setTitle(body.title().trim());
        o.setJobLink(jobLink);
        o.setFieldId(profession.field().getId());
        o.setSpecializationId(profession.specialization().getId());
        o.setIndustryId(industryId);
        o.getSkills().addAll(skills.forJob(body.skills(), referrerId));   // one shared list: any spelling, new ones wait for review
        o.setSeniority(blankToNull(body.seniority()));
        o.setLocation(blankToNull(body.location()));
        o.setDescription(body.description());
        o.setInternal(internal);
        o.setEmploymentType(blankToNull(body.employmentType()));
        o.setWorkMode(blankToNull(body.workMode()));
        o.setApplicationDeadline(body.applicationDeadline());
        o.setCreatedAt(Instant.now(clock));
        opportunities.saveAndFlush(o);

        skills.afterJobSaved(o.getSkills());
        newOffer(o.getId(), referrerId, body.price(), body.capacity(), body.capacityMode());

        notifyNewOpportunity(o, referrerId);
        return toDto(o);
    }

    /**
     * Spec 4.4: verified colleagues are asked to offer referrals too (their link opens the page in referrer mode,
     * ready to join), and candidates interested in the role or the company hear about it. Nobody is notified
     * twice, and the poster is never notified about their own post.
     */
    private void notifyNewOpportunity(Opportunity o, Long posterId) {
        String company = companyName(o.getCompanyId());
        List<Long> colleagues = referrers.findVerifiedColleagues(o.getCompanyId(), posterId);
        notifications.notifyAllGrouped(colleagues, NotificationType.NEW_OPPORTUNITY_IN_COMPANY, Map.of("opportunityId", o.getId(),
                "title", o.getTitle(), "company", company, "link", "/opportunities/" + o.getId() + "?join=1"), "/opportunities");

        java.util.Set<Long> skip = new java.util.HashSet<>(colleagues);
        skip.add(posterId);
        // a keyword that is a skill matches that skill and its narrower ones (Spring → Spring Boot);
        // other keywords look in the title, the description and the skills
        String text = o.getTitle() + " " + (o.getDescription() == null ? "" : o.getDescription()) + " "
                + o.getSkills().stream().map(s -> s.getName()).collect(java.util.stream.Collectors.joining(" , "));
        java.util.Set<Long> jobSkills = o.getSkills().stream().map(s -> s.getId()).collect(java.util.stream.Collectors.toSet());
        List<Long> candidates = interests.findMatching(o.getFieldId(), o.getSpecializationId(), o.getIndustryId(),
                        o.getCompanyId(), o.getSeniority(), o.getLocation())
                .stream().filter(i -> i.getKeyword() == null || keywordMatches(i.getKeyword(), text, jobSkills))
                .map(i -> i.getUserId()).distinct().filter(id -> !skip.contains(id)).toList();
        notifications.notifyAllGrouped(candidates, NotificationType.NEW_OPPORTUNITY_MATCH, Map.of("opportunityId", o.getId(),
                "title", o.getTitle(), "company", company, "link", "/opportunities/" + o.getId()), "/opportunities");
    }

    private boolean keywordMatches(String keyword, String text, java.util.Set<Long> jobSkills) {
        java.util.Set<Long> asSkill = skills.withNarrower(keyword);
        if (!asSkill.isEmpty() && asSkill.stream().anyMatch(jobSkills::contains)) return true;
        return mentions(text, keyword);
    }

    /** Whole word, any case: "java" matches "Java developer" but not "JavaScript". */
    static boolean mentions(String text, String keyword) {
        return java.util.regex.Pattern.compile("(?<![\\p{L}\\p{N}])" + java.util.regex.Pattern.quote(keyword) + "(?![\\p{L}\\p{N}])",
                java.util.regex.Pattern.CASE_INSENSITIVE | java.util.regex.Pattern.UNICODE_CASE).matcher(text).find();
    }

    private java.time.LocalDate today() {
        return java.time.LocalDate.now(clock.withZone(com.insider.referral.common.TimeConfig.CAIRO));
    }

    /** Another employee of the same company offers to refer for an existing opportunity (spec 4.2). */
    @Transactional
    public OfferCard join(Long referrerId, Long opportunityId, JoinOpportunity body) {
        ReferrerProfile me = guards.requireVerifiedReferrer(referrerId);
        requireCanPost(me, offerPrice(body.price()));
        Opportunity o = openOpportunity(opportunityId);
        if (!o.getCompanyId().equals(me.getCompanyId())) {
            throw ApiException.forbidden("You can only refer for your own company");
        }
        if (offers.existsByOpportunityIdAndReferrerIdAndStatusNot(opportunityId, referrerId, ReferrerOffer.Status.DELETED)) {
            throw ApiException.conflict("ALREADY_JOINED", "You already have an offer on this opportunity");
        }
        return toCard(newOffer(opportunityId, referrerId, body.price(), body.capacity(), body.capacityMode()));
    }

    @Transactional
    public OfferCard updateOffer(Long referrerId, Long offerId, UpdateOffer body) {
        ReferrerOffer offer = offers.findForUpdate(offerId).orElseThrow(() -> ApiException.notFound("Offer"));
        if (!offer.getReferrerId().equals(referrerId)) throw ApiException.notFound("Offer");
        if (offer.getStatus() == ReferrerOffer.Status.DELETED || offer.getStatus() == ReferrerOffer.Status.CLEARED) {
            throw ApiException.conflict("OFFER_CLOSED", "Offer is closed");
        }
        if (body.price() != null && body.price().compareTo(offer.getPrice()) != 0) {
            BigDecimal price = offerPrice(body.price());
            // a free offer turning paid needs the InstaPay details job seekers pay to
            if (price.signum() > 0) requirePayoutDetails(referrers.findById(referrerId).orElseThrow());
            offer.setPrice(price); // existing requests keep their price
        }
        if (body.capacityMode() != null && body.capacityMode() != offer.getCapacityMode()) {
            // recount what counts against the limit in the new mode
            offer.setCapacityMode(body.capacityMode());
            offer.setAcceptedCount((int) requests.countByOfferIdAndStatusIn(offer.getId(),
                    body.capacityMode() == ReferrerOffer.CapacityMode.AT_A_TIME ? IN_PROGRESS : COUNTED_IN_TOTAL));
        }
        int capacity = body.capacity() != null ? body.capacity() : offer.getCapacity();
        if (capacity < offer.getAcceptedCount()) {
            throw ApiException.badRequest("CAPACITY_TOO_LOW", "The limit can't be below the candidates it already counts ("
                    + offer.getAcceptedCount() + ")");
        }
        offer.setCapacity(capacity);
        offer.syncCapacityStatus();
        return toCard(offer);
    }

    /**
     * A referrer withdraws their offer (pending requests on it close; points are not given back). The post stays while a
     * colleague still refers on it; when nobody does, it's removed. Admins can remove anyone's offer.
     */
    @Transactional
    public WithdrawResult deleteOffer(Actor actor, Long offerId) {
        ReferrerOffer offer = offers.findForUpdate(offerId).orElseThrow(() -> ApiException.notFound("Offer"));
        if (actor.type() != com.insider.referral.request.ActorType.ADMIN && !offer.getReferrerId().equals(actor.userId())) {
            throw ApiException.notFound("Offer");
        }
        if (offer.getStatus() != ReferrerOffer.Status.DELETED) {
            requestService.closeForDeletedOffer(offer, actor, ReferralRequestService.REASON_OFFER_DELETED);
            offer.setStatus(ReferrerOffer.Status.DELETED);
            if (actor.type() == com.insider.referral.request.ActorType.ADMIN) {
                audit.log(actor.userId(), "OFFER_DELETE", "referrer_offer", offerId, null);
            }
        }
        return afterOfferClosed(offer);
    }

    /**
     * An offer stopped taking requests (withdrawn, or "I'm done"). Colleagues still referring keep the post going;
     * if the creator left, the post passes to the colleague who joined first. Nobody left: the post is removed.
     */
    @Transactional
    public WithdrawResult afterOfferClosed(ReferrerOffer closed) {
        Opportunity o = opportunities.findById(closed.getOpportunityId()).orElseThrow(() -> ApiException.notFound("Opportunity"));
        if (o.getStatus() != Opportunity.Status.OPEN) return new WithdrawResult(o.getStatus() == Opportunity.Status.DELETED, 0, false);
        List<ReferrerOffer> active = offers.findByOpportunityIdAndStatusIn(o.getId(), EnumSet.of(ReferrerOffer.Status.OPEN, ReferrerOffer.Status.FULL))
                .stream().filter(x -> !x.getId().equals(closed.getId()))
                .sorted(java.util.Comparator.comparing(ReferrerOffer::getCreatedAt)).toList();
        if (active.isEmpty()) {
            o.setStatus(Opportunity.Status.DELETED);
            return new WithdrawResult(true, 0, false);
        }
        boolean handedOver = false;
        if (o.getCreatedBy().equals(closed.getReferrerId())) {
            Long next = active.get(0).getReferrerId();
            o.setCreatedBy(next);
            handedOver = true;
            notifications.notify(next, NotificationType.OPPORTUNITY_HANDED_OVER, Map.of("opportunityId", o.getId(),
                    "title", o.getTitle(), "link", "/opportunities/" + o.getId()));
        }
        return new WithdrawResult(false, active.size(), handedOver);
    }

    /** After "I'm done" on an offer (the request side closes its requests). */
    @Transactional
    public WithdrawResult afterOfferCleared(Long offerId) {
        return afterOfferClosed(offers.findById(offerId).orElseThrow(() -> ApiException.notFound("Offer")));
    }

    /**
     * Creator or admin. The creator removes only their own part while colleagues still refer on the post (it passes
     * to one of them); with nobody else, or for an admin, every offer closes and pre-referral requests become
     * OPPORTUNITY_DELETED (refunded).
     */
    @Transactional
    public WithdrawResult deleteOpportunity(Actor actor, Long opportunityId) {
        Opportunity o = opportunities.findById(opportunityId).orElseThrow(() -> ApiException.notFound("Opportunity"));
        boolean admin = actor.type() == com.insider.referral.request.ActorType.ADMIN;
        if (!admin && !o.getCreatedBy().equals(actor.userId())) throw ApiException.forbidden("Only the creator can delete it");
        if (o.getStatus() == Opportunity.Status.DELETED) return new WithdrawResult(true, 0, false);
        if (!admin) {
            var mine = offers.findByOpportunityIdAndStatusIn(opportunityId,
                    EnumSet.of(ReferrerOffer.Status.OPEN, ReferrerOffer.Status.FULL, ReferrerOffer.Status.CLEARED)).stream()
                    .filter(x -> x.getReferrerId().equals(actor.userId())).findFirst();
            boolean othersRefer = offers.findByOpportunityIdAndStatusIn(opportunityId, EnumSet.of(ReferrerOffer.Status.OPEN, ReferrerOffer.Status.FULL))
                    .stream().anyMatch(x -> !x.getReferrerId().equals(actor.userId()));
            if (othersRefer) {
                if (mine.isPresent()) return deleteOffer(actor, mine.get().getId());
                return afterOfferClosed(offers.findByOpportunityIdAndStatusIn(opportunityId, EnumSet.of(ReferrerOffer.Status.DELETED)).stream()
                        .filter(x -> x.getReferrerId().equals(actor.userId())).findFirst()
                        .orElseThrow(() -> ApiException.conflict("OTHERS_REFERRING", "Colleagues still refer on this post")));
            }
        }
        for (ReferrerOffer offer : offers.findByOpportunityIdAndStatusIn(opportunityId,
                EnumSet.of(ReferrerOffer.Status.OPEN, ReferrerOffer.Status.FULL, ReferrerOffer.Status.CLEARED))) {
            requestService.closeForDeletedOffer(offer, actor, ReferralRequestService.REASON_OPPORTUNITY_DELETED);
            offer.setStatus(ReferrerOffer.Status.DELETED);
        }
        o.setStatus(Opportunity.Status.DELETED);
        if (admin) audit.log(actor.userId(), "OPPORTUNITY_DELETE", "opportunity", opportunityId, null);
        return new WithdrawResult(true, 0, false);
    }

    // ---- reads ----

    /** Every filter is optional; the ones given must all match. Category filters use codes from GET /taxonomy. */
    public record Filters(String q, Long companyId, String field, String specialization, String industry, String skill,
                          String seniority, String workMode, String employmentType, String location) {}

    public Page<OpportunityDto> search(Filters f, int page, int size) {
        // a skill filter includes the narrower skills (Spring → Spring Boot); an unknown skill finds nothing
        boolean bySkill = f.skill() != null && !f.skill().isBlank();
        java.util.Set<Long> skillIds = bySkill ? skills.withNarrower(f.skill()) : java.util.Set.of();
        // a search for a skill under any spelling ("springboot") finds its jobs too
        java.util.Set<Long> qSkillIds = f.q() == null || f.q().isBlank() ? java.util.Set.of() : skills.withNarrower(f.q());
        // one field, or several separated by commas (the person's own categories: "software-and-it,design-and-creative")
        java.util.List<Long> fieldIds = f.field() == null ? java.util.List.of()
                : java.util.Arrays.stream(f.field().split(",")).map(String::trim).filter(c -> !c.isEmpty())
                        .map(taxonomy::fieldId).toList();
        return opportunities.search(blankToNull(f.q()), f.companyId(), !fieldIds.isEmpty(),
                fieldIds.isEmpty() ? java.util.List.of(-1L) : fieldIds,
                taxonomy.specializationId(f.specialization()), taxonomy.industryId(f.industry()), blankToNull(f.seniority()),
                blankToNull(f.workMode()), blankToNull(f.employmentType()), blankToNull(f.location()),
                bySkill, skillIds.isEmpty() ? java.util.List.of(-1L) : skillIds,
                !qSkillIds.isEmpty(), qSkillIds.isEmpty() ? java.util.List.of(-1L) : qSkillIds,
                PageRequest.of(page, Math.min(size, 50))).map(this::toDto);
    }

    public OpportunityDto get(Long id) {
        Opportunity o = opportunities.findById(id).filter(x -> x.getStatus() != Opportunity.Status.DELETED)
                .orElseThrow(() -> ApiException.notFound("Opportunity"));
        return toDto(o);
    }

    /** Referrer cards for candidates: only public views, ordered by price. */
    public List<OfferCard> offersFor(Long opportunityId) {
        get(opportunityId);
        return offers.findByOpportunityIdAndStatusIn(opportunityId, EnumSet.of(ReferrerOffer.Status.OPEN, ReferrerOffer.Status.FULL))
                .stream().map(this::toCard)
                .sorted((a, b) -> a.price().compareTo(b.price()))
                .toList();
    }

    public List<MyOffer> myOffers(Long referrerId) {
        return offers.findByReferrerIdAndStatusNotOrderByCreatedAtDesc(referrerId, ReferrerOffer.Status.DELETED).stream()
                .map(of -> new MyOffer(of.getId(), toDto(opportunities.findById(of.getOpportunityId()).orElseThrow()),
                        of.getPrice(), of.getCapacity(),
                        (int) offers.findByOpportunityIdAndStatusIn(of.getOpportunityId(), EnumSet.of(ReferrerOffer.Status.OPEN, ReferrerOffer.Status.FULL))
                                .stream().filter(x -> !x.getId().equals(of.getId())).count(), of.getAcceptedCount(), of.getCapacityMode(), of.getStatus(), of.getCreatedAt()))
                .toList();
    }

    // ---- helpers ----

    /** Requests that count against an AT_A_TIME limit: accepted, not yet referred. */
    private static final java.util.Set<com.insider.referral.request.RequestStatus> IN_PROGRESS =
            EnumSet.of(com.insider.referral.request.RequestStatus.ACCEPTED);
    /** Requests that count against a TOTAL limit: accepted at some point and not dropped before the referral. */
    private static final java.util.Set<com.insider.referral.request.RequestStatus> COUNTED_IN_TOTAL = EnumSet.of(
            com.insider.referral.request.RequestStatus.ACCEPTED, com.insider.referral.request.RequestStatus.REFERRED,
            com.insider.referral.request.RequestStatus.INTERVIEW_SCHEDULED, com.insider.referral.request.RequestStatus.PAID,
            com.insider.referral.request.RequestStatus.COMPLETED, com.insider.referral.request.RequestStatus.NOT_SELECTED);

    private ReferrerOffer newOffer(Long opportunityId, Long referrerId, BigDecimal price, int capacity,
                                   ReferrerOffer.CapacityMode mode) {
        ReferrerOffer offer = new ReferrerOffer();
        offer.setOpportunityId(opportunityId);
        offer.setReferrerId(referrerId);
        offer.setPrice(offerPrice(price));
        offer.setCapacity(capacity);
        offer.setCapacityMode(mode == null ? ReferrerOffer.CapacityMode.TOTAL : mode);
        offer.setCreatedAt(Instant.now(clock));
        return offers.save(offer);
    }

    private Opportunity openOpportunity(Long id) {
        Opportunity o = opportunities.findById(id).orElseThrow(() -> ApiException.notFound("Opportunity"));
        if (o.getStatus() != Opportunity.Status.OPEN) throw ApiException.conflict("OPPORTUNITY_CLOSED", "Opportunity is closed");
        return o;
    }

    private String companyName(Long id) {
        return companies.findById(id).map(Company::getName).orElse(null);
    }

    private OpportunityDto toDto(Opportunity o) {
        return new OpportunityDto(o.getId(), o.getCompanyId(), companyName(o.getCompanyId()), o.getTitle(), o.getJobLink(),
                taxonomy.field(o.getFieldId()), taxonomy.specialization(o.getSpecializationId()),
                taxonomy.industry(o.getIndustryId()),
                o.getSkills().stream().map(s -> s.getName()).sorted(String.CASE_INSENSITIVE_ORDER).toList(),
                o.getSeniority(), o.getLocation(), o.getDescription(),
                o.isInternal(), o.getEmploymentType(), o.getWorkMode(), o.getApplicationDeadline(),
                o.getApplicationDeadline() != null && o.getApplicationDeadline().isBefore(today()),
                o.getStatus(), offers.countByOpportunityIdAndStatus(o.getId(), ReferrerOffer.Status.OPEN), o.getCreatedAt());
    }

    private OfferCard toCard(ReferrerOffer of) {
        return new OfferCard(of.getId(), of.getPrice(), of.getCapacity(), of.remaining(), of.getStatus(), of.getCapacityMode(),
                presenter.present(of.getReferrerId()));
    }

    /**
     * Posting (or joining) needs: every commission sent with its payment proof (a proof waiting for review is fine,
     * a rejected one isn't), and, for a paid offer with direct payouts, the InstaPay number and name job seekers pay to.
     */
    /**
     * The price an offer gets: the referrer's (0 = free), or the default when they gave none. Above the admins'
     * {@link SettingKey#MAX_OFFER_PRICE} is refused; a default above it is lowered to it.
     */
    BigDecimal offerPrice(BigDecimal asked) {
        BigDecimal max = settings.getDecimal(SettingKey.MAX_OFFER_PRICE);
        if (asked == null) return settings.getDecimal(SettingKey.DEFAULT_OFFER_PRICE).min(max).max(BigDecimal.ZERO);
        if (asked.signum() < 0) throw ApiException.badRequest("INVALID_PRICE", "The price can't be negative");
        if (asked.compareTo(max) > 0) {
            throw ApiException.badRequest("PRICE_ABOVE_MAX", "The highest price allowed is " + max.stripTrailingZeros().toPlainString() + " EGP");
        }
        return asked;
    }

    private void requireCanPost(ReferrerProfile me, BigDecimal price) {
        Long referrerId = me.getUserId();
        if (commissionGate != null && commissionGate.hasRejectedCommissionProof(referrerId)) {
            throw ApiException.conflict("COMMISSION_PROOF_REJECTED", "We couldn't accept your commission proof. Upload a new one to post jobs again");
        }
        if (commissionGate != null && commissionGate.hasUnpaidCommission(referrerId)) {
            throw ApiException.conflict("COMMISSION_UNPAID", "Send our commission and upload the proof to post opportunities again");
        }
        // a free referral has nothing to pay, so no InstaPay details are needed for it
        if (price.signum() > 0) requirePayoutDetails(me);
    }

    private static void requirePayoutDetails(ReferrerProfile me) {
        if (me.getPayoutMode() == ReferrerProfile.PayoutMode.DIRECT
                && (me.getInstapayNumber() == null || me.getInstapayNumber().isBlank() || me.getInstapayName() == null)) {
            throw ApiException.conflict("PAYOUT_DETAILS_REQUIRED", "Add your InstaPay number and name in your profile to post jobs");
        }
    }

    private static String blankToNull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }
}
