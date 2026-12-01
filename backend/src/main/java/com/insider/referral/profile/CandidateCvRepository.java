package com.insider.referral.profile;

import java.util.List;
import java.util.Optional;

import org.springframework.data.jpa.repository.JpaRepository;

public interface CandidateCvRepository extends JpaRepository<CandidateCv, Long> {
    List<CandidateCv> findByUserIdOrderByIdAsc(Long userId);
    Optional<CandidateCv> findByIdAndUserId(Long id, Long userId);
    long countByUserId(Long userId);
}
