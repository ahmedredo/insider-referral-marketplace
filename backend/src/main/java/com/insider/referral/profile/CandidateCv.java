package com.insider.referral.profile;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/** A link to one of the job seeker's CVs (e.g. a Google Drive share link), with a name like "Backend Engineer". */
@Entity
@Table(name = "candidate_cvs")
@Getter @Setter @NoArgsConstructor
public class CandidateCv {
    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private Long userId;
    private String label;
    private String url;
    private Instant createdAt;
}
