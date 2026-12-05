package com.insider.referral.profile;

import java.time.Instant;
import java.util.Optional;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;

import jakarta.persistence.LockModeType;

public interface CandidateProfileRepository extends JpaRepository<CandidateProfile, Long> {

    boolean existsByFullNameIgnoreCaseAndUserIdNot(String fullName, Long userId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select p from CandidateProfile p where p.userId = :userId")
    Optional<CandidateProfile> findForUpdate(Long userId);

    /** Daily reset (spec 5): unused points do not accumulate. */
    @Modifying
    @Query("update CandidateProfile p set p.pointsBalance = :points, p.pointsResetAt = :now")
    int resetAll(int points, Instant now);
}
