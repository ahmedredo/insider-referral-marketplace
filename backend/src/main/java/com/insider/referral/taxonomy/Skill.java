package com.insider.referral.taxonomy;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/**
 * One skill in the shared list (Java, SolidWorks, IFRS, ...). Other ways of writing it are aliases
 * ({@link SkillAliasRepository}); {@code key} is the lower-case, single-spaced name.
 * <ul>
 *   <li>ACTIVE: suggested to everyone.</li>
 *   <li>PENDING: added by someone, works on their job, waits for review (or for a few more people to use it).</li>
 *   <li>MERGED: was a duplicate; {@code mergedIntoId} is the skill it became.</li>
 * </ul>
 */
@Entity
@Table(name = "skills")
@Getter @Setter @NoArgsConstructor
public class Skill {
    public enum Type { SKILL, TOOL, CERTIFICATION }
    public enum Status { ACTIVE, PENDING, MERGED }

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private String key;
    private String name;
    @Enumerated(EnumType.STRING)
    private Type type = Type.SKILL;
    @Enumerated(EnumType.STRING)
    private Status status = Status.ACTIVE;
    private Long mergedIntoId;
    private Long createdBy;
    private Instant createdAt;
}
