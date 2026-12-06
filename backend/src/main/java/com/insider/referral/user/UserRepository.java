package com.insider.referral.user;

import java.util.List;
import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface UserRepository extends JpaRepository<User, Long> {
    Optional<User> findByEmailIgnoreCase(String email);
    Optional<User> findByGoogleSub(String googleSub);
    Optional<User> findByAppleSub(String appleSub);
    /** {@code username} must already be lowercase ({@link Normalizers#username}). */
    Optional<User> findByUsername(String username);
    boolean existsByUsername(String username);
    boolean existsByEmailIgnoreCase(String email);
    boolean existsByLinkedinUrl(String linkedinUrl);
    boolean existsByRole(Role role);

    @Query("select u.id from User u where u.role = com.insider.referral.user.Role.ADMIN and u.status = com.insider.referral.user.User.Status.ACTIVE")
    List<Long> findActiveAdminIds();

    @Query("""
           select u from User u
           where (:role is null
                  or (:role = com.insider.referral.user.Role.ADMIN and u.role = :role)
                  or (:role = com.insider.referral.user.Role.CANDIDATE and exists (select 1 from CandidateProfile c where c.userId = u.id))
                  or (:role = com.insider.referral.user.Role.REFERRER and exists (select 1 from ReferrerProfile r where r.userId = u.id)))
             and (:both = false or (exists (select 1 from CandidateProfile c2 where c2.userId = u.id)
                                    and exists (select 1 from ReferrerProfile r2 where r2.userId = u.id)))
             and (:status is null or u.status = :status)
             and (:approval is null or u.approvalStatus = :approval)
             and (:q is null or u.username like lower(concat('%', cast(:q as string), '%'))
                  or lower(u.email) like lower(concat('%', cast(:q as string), '%'))
                  or lower(u.linkedinUrl) like lower(concat('%', cast(:q as string), '%'))
                  or exists (select 1 from CandidateProfile c3 where c3.userId = u.id
                             and lower(c3.fullName) like lower(concat('%', cast(:q as string), '%')))
                  or exists (select 1 from ReferrerProfile r3 where r3.userId = u.id
                             and (lower(r3.fullName) like lower(concat('%', cast(:q as string), '%'))
                                  or lower(r3.nickname) like lower(concat('%', cast(:q as string), '%')))))
           order by case when u.approvalStatus = com.insider.referral.user.User.Approval.PENDING then 0 else 1 end, u.createdAt desc
           """)
    Page<User> search(String q, Role role, boolean both, User.Status status, User.Approval approval, Pageable page);

    /** New job seeker / referrer accounts waiting for an admin's review. */
    long countByApprovalStatusAndRoleNot(User.Approval approvalStatus, Role role);

    /** Rows of (role, status, count); a user holding both roles is counted under each. */
    @Query("""
           select 'CANDIDATE', u.status, count(u) from User u
           where exists (select 1 from CandidateProfile c where c.userId = u.id) group by u.status
           """)
    List<Object[]> countCandidatesByStatus();

    @Query("""
           select 'REFERRER', u.status, count(u) from User u
           where exists (select 1 from ReferrerProfile r where r.userId = u.id) group by u.status
           """)
    List<Object[]> countReferrersByStatus();

    @Query("select 'ADMIN', u.status, count(u) from User u where u.role = com.insider.referral.user.Role.ADMIN group by u.status")
    List<Object[]> countAdminsByStatus();

    default List<Object[]> countByRoleAndStatus() {
        List<Object[]> all = new java.util.ArrayList<>(countCandidatesByStatus());
        all.addAll(countReferrersByStatus());
        all.addAll(countAdminsByStatus());
        return all;
    }
}
