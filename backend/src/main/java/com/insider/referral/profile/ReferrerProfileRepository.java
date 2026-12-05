package com.insider.referral.profile;

import java.util.List;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface ReferrerProfileRepository extends JpaRepository<ReferrerProfile, Long> {
    boolean existsByNicknameIgnoreCaseAndUserIdNot(String nickname, Long userId);
    boolean existsByNicknameIgnoreCase(String nickname);

    boolean existsByFullNameIgnoreCaseAndUserIdNot(String fullName, Long userId);
    long countByCompanyId(Long companyId);

    @Query("select p.userId from ReferrerProfile p where p.companyId = :companyId and p.verificationStatus = 'VERIFIED' and p.userId <> :excludeUserId")
    List<Long> findVerifiedColleagues(Long companyId, Long excludeUserId);
}
