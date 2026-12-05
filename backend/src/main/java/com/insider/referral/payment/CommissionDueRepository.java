package com.insider.referral.payment;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;

import com.insider.referral.profile.ReferrerProfile.PayoutMode;

import jakarta.persistence.LockModeType;

public interface CommissionDueRepository extends JpaRepository<CommissionDue, Long> {
    List<CommissionDue> findByReferrerIdOrderByCreatedAtDesc(Long referrerId);

    List<CommissionDue> findByStatusOrderByCreatedAtAsc(CommissionDue.Status status);

    long countByStatus(CommissionDue.Status status);

    boolean existsByReferrerIdAndStatus(Long referrerId, CommissionDue.Status status);

    boolean existsByReferrerIdAndStatusAndDueAtBefore(Long referrerId, CommissionDue.Status status, Instant now);

    List<CommissionDue> findByStatusAndDueAtBeforeAndOverdueNotifiedFalse(CommissionDue.Status status, Instant now);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select c from CommissionDue c where c.id = :id")
    Optional<CommissionDue> findForUpdate(Long id);

    @Query("select coalesce(sum(c.amount), 0) from CommissionDue c where c.status = :status")
    BigDecimal sumAmount(CommissionDue.Status status);
}
