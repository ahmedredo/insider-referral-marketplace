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
    /** {@code username} must already be lowercase ({@link Normalizers#username}). */
    Optional<User> findByUsername(String username);
    boolean existsByUsername(String username);
    boolean existsByEmailIgnoreCase(String email);
    boolean existsByLinkedinUrl(String linkedinUrl);
    boolean existsByRole(Role role);

    @Query("""
           select u from User u
           where (:role is null
                  or (:role = com.insider.referral.user.Role.ADMIN and u.role = :role)
                  or (:role = com.insider.referral.user.Role.CANDIDATE and exists (select 1 from CandidateProfile c where c.userId = u.id))
                  or (:role = com.insider.referral.user.Role.REFERRER and exists (select 1 from ReferrerProfile r where r.userId = u.id)))
             and (:status is null or u.status = :status)
             and (:q is null or u.username like lower(concat('%', cast(:q as string), '%'))
                  or lower(u.email) like lower(concat('%', cast(:q as string), '%'))
                  or lower(u.linkedinUrl) like lower(concat('%', cast(:q as string), '%')))
           order by u.createdAt desc
           """)
    Page<User> search(String q, Role role, User.Status status, Pageable page);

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
