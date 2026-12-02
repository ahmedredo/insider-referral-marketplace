package com.insider.referral.taxonomy;

import java.util.List;
import java.util.Optional;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;

public interface SkillRepository extends JpaRepository<Skill, Long> {
    Optional<Skill> findByKey(String key);

    /** (skill id, jobs using it, distinct people who posted those jobs). */
    @Query(value = """
           select os.skill_id, count(*), count(distinct o.created_by)
           from opportunity_skills os join opportunities o on o.id = os.opportunity_id
           group by os.skill_id
           """, nativeQuery = true)
    List<Object[]> usage();
}
