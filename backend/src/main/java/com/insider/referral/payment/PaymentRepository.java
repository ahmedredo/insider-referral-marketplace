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

public interface PaymentRepository extends JpaRepository<Payment, Long> {
    Optional<Payment> findByRequestId(Long requestId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select p from Payment p where p.requestId = :requestId")
    Optional<Payment> findByRequestIdForUpdate(Long requestId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select p from Payment p where p.id = :id")
    Optional<Payment> findForUpdate(Long id);

    List<Payment> findByStatus(Payment.Status status);

    long countByStatusAndMode(Payment.Status status, PayoutMode mode);

    @Query("""
           select p from Payment p
           where (:status is null or p.status = :status) and (:mode is null or p.mode = :mode)
           order by p.createdAt desc
           """)
    List<Payment> search(Payment.Status status, PayoutMode mode, Pageable page);

    /** Amount paid by candidates and confirmed (GMV). */
    @Query("select coalesce(sum(p.amount), 0) from Payment p where p.status in :statuses")
    BigDecimal sumAmount(Collection<Payment.Status> statuses);

    /** Platform revenue already in hand from Via-platform payments. */
    @Query("select coalesce(sum(p.commissionAmount), 0) from Payment p where p.mode = 'PLATFORM' and p.status in :statuses")
    BigDecimal sumPlatformCommission(Collection<Payment.Status> statuses);
}
