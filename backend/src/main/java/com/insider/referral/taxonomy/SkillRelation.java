package com.insider.referral.taxonomy;

import java.io.Serializable;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.EqualsAndHashCode;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/**
 * BROADER: {@code from} is a narrower part of {@code to} (Spring Boot → Spring Framework); a search for the broader
 * skill also finds the narrower ones. RELATED: often used together (stored once, from the lower id).
 */
@Entity
@Table(name = "skill_relations")
@IdClass(SkillRelation.Key.class)
@Getter @Setter @NoArgsConstructor @AllArgsConstructor
public class SkillRelation {
    public enum Type { BROADER, RELATED }

    @Id private Long fromId;
    @Id private Long toId;
    @Id @Enumerated(EnumType.STRING) private Type type;

    @Getter @Setter @NoArgsConstructor @AllArgsConstructor @EqualsAndHashCode
    public static class Key implements Serializable {
        private Long fromId;
        private Long toId;
        private Type type;
    }
}
