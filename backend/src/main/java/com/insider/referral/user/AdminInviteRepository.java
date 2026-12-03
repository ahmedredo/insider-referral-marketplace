package com.insider.referral.user;

import java.util.List;
import java.util.Optional;

import org.springframework.data.jpa.repository.JpaRepository;

public interface AdminInviteRepository extends JpaRepository<AdminInvite, Long> {
    Optional<AdminInvite> findByEmailIgnoreCaseAndAcceptedAtIsNull(String email);
    List<AdminInvite> findByAcceptedAtIsNullOrderByCreatedAtDesc();
}
