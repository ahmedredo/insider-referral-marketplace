package com.insider.referral.opportunity;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

@Entity
@Table(name = "opportunities")
@Getter @Setter @NoArgsConstructor
public class Opportunity {
    public enum Status { OPEN, CLOSED, DELETED }

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private Long companyId;
    private Long createdBy;
    private String title;
    private String jobLink;
    /** Profession: the specialization, and its field (kept here so "all Engineering" is one indexed filter). */
    private Long fieldId;
    private Long specializationId;
    /** What the employer does (defaults to the company's industry). */
    private Long industryId;
    @ManyToMany(fetch = FetchType.EAGER)
    @JoinTable(name = "opportunity_skills", joinColumns = @JoinColumn(name = "opportunity_id"),
               inverseJoinColumns = @JoinColumn(name = "skill_id"))
    @org.hibernate.annotations.BatchSize(size = 50)
    private java.util.Set<com.insider.referral.taxonomy.Skill> skills = new java.util.LinkedHashSet<>();
    private String seniority;
    private String location;
    private String description;
    /** Not advertised publicly: candidates can only get in through a referral, so no job link is needed. */
    private boolean internal;
    /** FULL_TIME, PART_TIME, CONTRACT or INTERNSHIP. */
    private String employmentType;
    /** ONSITE, HYBRID or REMOTE. */
    private String workMode;
    /** Last day to request a referral (Cairo time); null = open until closed. */
    private java.time.LocalDate applicationDeadline;
    @Enumerated(EnumType.STRING)
    private Status status = Status.OPEN;
    private Instant createdAt;
}
