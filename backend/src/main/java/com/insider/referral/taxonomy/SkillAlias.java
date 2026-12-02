package com.insider.referral.taxonomy;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/** One way of writing a skill. {@code aliasKey}: letters, digits and + # & only ("Spring-Boot" -> "springboot"). */
@Entity
@Table(name = "skill_aliases")
@Getter @Setter @NoArgsConstructor
public class SkillAlias {
    @Id
    private String aliasKey;
    private Long skillId;
    /** As written, shown in suggestions: "springboot" → Spring Boot. */
    private String name;
}
