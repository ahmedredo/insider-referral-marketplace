package com.insider.referral.verification;

import java.util.List;
import java.util.Optional;

import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;

public interface VerificationRequestRepository extends JpaRepository<VerificationRequest, Long> {
    Optional<VerificationRequest> findFirstByUserIdOrderByCreatedAtDesc(Long userId);
    /** The latest work check of a referrer (it has a company; a LinkedIn-only check has none). */
    Optional<VerificationRequest> findFirstByUserIdAndCompanyIdIsNotNullOrderByCreatedAtDesc(Long userId);
    List<VerificationRequest> findByUserIdAndStatus(Long userId, VerificationRequest.Status status);
    long countByStatus(VerificationRequest.Status status);

    List<VerificationRequest> findByStatusOrderByCreatedAtAsc(VerificationRequest.Status status, Pageable page);
}
