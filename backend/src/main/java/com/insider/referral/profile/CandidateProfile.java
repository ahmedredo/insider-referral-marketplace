package com.insider.referral.profile;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

@Entity
@Table(name = "candidate_profiles")
@Getter @Setter @NoArgsConstructor
public class CandidateProfile {
    @Id
    private Long userId;
    private String fullName;
    /** Real photo, the same as on LinkedIn; shown to the employee reviewing a request. */
    private Long photoFileId;
    private Long defaultCvFileId;
    private int pointsBalance;
    private Instant pointsResetAt;
}
