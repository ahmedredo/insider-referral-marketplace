package com.insider.referral.user;

import java.util.Optional;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;

public interface RefreshTokenRepository extends JpaRepository<RefreshToken, Long> {
    Optional<RefreshToken> findByTokenHash(String tokenHash);

    @Modifying
    @Query("update RefreshToken t set t.revoked = true where t.userId = :userId and t.revoked = false")
    int revokeAllForUser(Long userId);

    /** Sessions that can never be used again: expired, or revoked a while ago (kept a week for reuse detection). */
    @Modifying
    @Query("delete from RefreshToken t where t.expiresAt < :now or (t.revoked = true and t.createdAt < :revokedBefore)")
    int purge(java.time.Instant now, java.time.Instant revokedBefore);
}
