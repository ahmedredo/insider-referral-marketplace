package com.insider.referral.opportunity;

import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface OpportunityRepository extends JpaRepository<Opportunity, Long> {
    long countByCompanyId(Long companyId);


    /** Dedup lookup (spec 4.1): same company + same job link or job id, still open. */
    @Query("""
           select o from Opportunity o
           where o.companyId = :companyId and o.status = 'OPEN'
             and ((:jobLink is not null and lower(o.jobLink) = lower(cast(:jobLink as string)))
               or (:jobExternalId is not null and lower(o.jobExternalId) = lower(cast(:jobExternalId as string))))
           """)
    Optional<Opportunity> findOpenDuplicate(Long companyId, String jobLink, String jobExternalId);

    @Query("""
           select o from Opportunity o
           where o.status = 'OPEN'
             and (:companyId is null or o.companyId = :companyId)
             and (:fieldId is null or o.fieldId = :fieldId)
             and (:specializationId is null or o.specializationId = :specializationId)
             and (:industryId is null or o.industryId = :industryId)
             and (:seniority is null or o.seniority = :seniority)
             and (:workMode is null or o.workMode = :workMode)
             and (:employmentType is null or o.employmentType = :employmentType)
             and (:location is null or lower(o.location) like lower(concat('%', cast(:location as string), '%')))
             and (:bySkill = false or exists (select 1 from Opportunity x join x.skills s where x.id = o.id and s.id in :skillIds))
             and (:q is null or lower(o.title) like lower(concat('%', cast(:q as string), '%'))
                  or (:qIsSkill = true and exists (select 1 from Opportunity x join x.skills s where x.id = o.id and s.id in :qSkillIds))
                  or exists (select 1 from Opportunity x join x.skills s where x.id = o.id
                             and s.key like lower(concat('%', cast(:q as string), '%')))
                  or exists (select 1 from com.insider.referral.taxonomy.JobSpecialization js where js.id = o.specializationId
                             and lower(js.name) like lower(concat('%', cast(:q as string), '%'))))
           order by o.createdAt desc
           """)
    Page<Opportunity> search(String q, Long companyId, Long fieldId, Long specializationId, Long industryId, String seniority,
                             String workMode, String employmentType, String location,
                             boolean bySkill, java.util.Collection<Long> skillIds,
                             boolean qIsSkill, java.util.Collection<Long> qSkillIds, Pageable page);

    @Query("select o.status, count(o) from Opportunity o group by o.status")
    java.util.List<Object[]> countByStatus();
}
