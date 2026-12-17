package com.insider.referral.request;

import java.time.Instant;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;

import jakarta.persistence.LockModeType;

public interface ReferralRequestRepository extends JpaRepository<ReferralRequest, Long> {


    /** File is a chat attachment or proof on a request where the user is a party. */
    @Query(value = """
            select exists (select 1 from chat_messages m join referral_requests r on r.id = m.request_id
                           where m.attachment_file_id = :fileId and m.deleted_at is null
                             and (r.candidate_id = :userId or r.referrer_id = :userId))
                or exists (select 1 from proofs p join referral_requests r on r.id = p.request_id
                           where p.file_id = :fileId
                             and (r.referrer_id = :userId or (r.candidate_id = :userId and p.type <> 'COMMISSION')))
            """, nativeQuery = true)
    boolean isSharedWithParty(Long fileId, Long userId);

    /**
     * A profile picture the user may see because the app shows it to them: any referrer's nickname picture,
     * the real photo of a referrer who shows their identity (PUBLIC), or the photo of a candidate who sent them a request.
     * An anonymous referrer's real photo is never on this list (spec 3.3, 13).
     */
    @Query(value = """
            select exists (select 1 from referrer_profiles p where p.nick_photo_file_id = :fileId)
                or exists (select 1 from referrer_profiles p where p.photo_file_id = :fileId and p.display_mode = 'PUBLIC')
                or exists (select 1 from candidate_profiles c join referral_requests r on r.candidate_id = c.user_id
                           where c.photo_file_id = :fileId and r.referrer_id = :userId)
            """, nativeQuery = true)
    boolean isVisiblePhoto(Long fileId, Long userId);

    List<ReferralRequest> findByCandidateIdAndStatusIn(Long candidateId, Collection<RequestStatus> statuses);

    @Query("select r.status, count(r) from ReferralRequest r group by r.status")
    List<Object[]> countByStatus();

    List<ReferralRequest> findByCandidateIdAndOpportunityId(Long candidateId, Long opportunityId);

    List<ReferralRequest> findByOfferIdAndStatusIn(Long offerId, Collection<RequestStatus> statuses);

    long countByOfferIdAndStatusIn(Long offerId, Collection<RequestStatus> statuses);

    @Query("select r.id from ReferralRequest r where r.status in :statuses and r.expiresAt < :now")
    List<Long> findExpiredIds(Collection<RequestStatus> statuses, Instant now);

    @Query("select r from ReferralRequest r where r.status in :statuses and r.expiresAt >= :from and r.expiresAt < :to")
    List<ReferralRequest> findExpiringBetween(Collection<RequestStatus> statuses, Instant from, Instant to);

    /** Referred, no open question, and the next "Any news?" is due (not while a report on it is open). */
    @Query("select r.id from ReferralRequest r where r.status = 'REFERRED' and r.disputed = false"
            + " and r.statusCheckAskedAt is null and r.statusCheckNextAt <= :now")
    List<Long> findStatusChecksDue(Instant now);

    /** Paid referrals whose "Any news?" question has gone unanswered since before :askedBefore and wasn't brought up again. */
    @Query("select r.id from ReferralRequest r where r.status = 'REFERRED' and r.price > 0 and r.statusCheckReminded = false"
            + " and r.statusCheckAskedAt <= :askedBefore")
    List<Long> findStatusChecksToRemind(Instant askedBefore);

    /** The referrer reported an interview, the job seeker hasn't answered, and the last reminder is older than :before. */
    @Query("select r.id from ReferralRequest r where r.status = 'INTERVIEW_SCHEDULED' and r.interviewClaimedAt is not null"
            + " and coalesce(r.interviewRemindedAt, r.interviewClaimedAt) <= :before")
    List<Long> findInterviewClaimsToRemind(Instant before);

    /** A paid referral whose "Any news?" question is unanswered since before :askedBefore: new requests wait for the answer. */
    @Query("select r.id from ReferralRequest r where r.candidateId = :candidateId and r.status = 'REFERRED' and r.price > 0"
            + " and r.statusCheckAskedAt <= :askedBefore order by r.statusCheckAskedAt")
    List<Long> statusCheckLockRequestIds(Long candidateId, Instant askedBefore);

    Page<ReferralRequest> findByCandidateIdOrderByCreatedAtDesc(Long candidateId, Pageable page);

    Page<ReferralRequest> findByReferrerIdOrderByCreatedAtDesc(Long referrerId, Pageable page);

    Page<ReferralRequest> findByReferrerIdAndStatusInOrderByCreatedAtDesc(Long referrerId, Collection<RequestStatus> statuses, Pageable page);

    /**
     * Requests that lock the job seeker's points: an interview was reported (by either side; also while the job seeker
     * disputes it, until an admin decides) and the job seeker hasn't sent their payment with a proof yet. Oldest first.
     */
    @Query(value = """
            select r.id from referral_requests r
            left join payments p on p.request_id = r.id
            where r.candidate_id = :candidateId and r.status = 'INTERVIEW_SCHEDULED' and r.price > 0
              and (p.id is null or p.status = 'DUE')
            order by r.id
            """, nativeQuery = true)
    List<Long> paymentLockRequestIds(Long candidateId);

    /** The referrer's first chat message opens the chat for the job seeker (no version bump: it isn't a state change). */
    @Modifying
    @Query(value = "update referral_requests set chat_started_at = :now where id = :id and chat_started_at is null", nativeQuery = true)
    int markChatStarted(Long id, Instant now);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select r from ReferralRequest r where r.id = :id")
    Optional<ReferralRequest> findForUpdate(Long id);

    /** Track record shown on referrer cards, even for anonymous referrers (spec 9). */
    interface ReferrerStatsRow {
        long getAccepted();
        long getReferred();
        long getInterviews();
        long getExpiredByReferrer();
        Double getAvgResponseSeconds();
    }

    @Query(value = """
            select
              count(distinct case when h.to_status = 'ACCEPTED' then h.request_id end)            as accepted,
              count(distinct case when h.to_status = 'REFERRED' then h.request_id end)            as referred,
              count(distinct case when h.to_status = 'INTERVIEW_SCHEDULED' then h.request_id end) as interviews,
              count(distinct case when h.to_status = 'EXPIRED' then h.request_id end)             as expiredByReferrer,
              avg(case when h.to_status = 'UNDER_REVIEW'
                       then extract(epoch from (h.created_at - r.created_at)) end)               as avgResponseSeconds
            from request_status_history h
            join referral_requests r on r.id = h.request_id
            where r.referrer_id = :referrerId
            """, nativeQuery = true)
    ReferrerStatsRow referrerStats(Long referrerId);
}
