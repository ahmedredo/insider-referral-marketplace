package com.insider.referral.taxonomy;

import java.util.List;

import org.springframework.data.jpa.repository.JpaRepository;

public interface SkillAliasRepository extends JpaRepository<SkillAlias, String> {
    List<SkillAlias> findBySkillId(Long skillId);
}
