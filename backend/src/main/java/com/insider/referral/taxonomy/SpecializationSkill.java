package com.insider.referral.taxonomy;

import java.io.Serializable;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.EqualsAndHashCode;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/** How typical a skill is for a specialization (1-10): suggested first when posting that kind of job. */
@Entity
@Table(name = "specialization_skills")
@IdClass(SpecializationSkill.Key.class)
@Getter @Setter @NoArgsConstructor @AllArgsConstructor
public class SpecializationSkill {
    @Id private Long specializationId;
    @Id private Long skillId;
    private short weight;

    @Getter @Setter @NoArgsConstructor @AllArgsConstructor @EqualsAndHashCode
    public static class Key implements Serializable {
        private Long specializationId;
        private Long skillId;
    }
}
