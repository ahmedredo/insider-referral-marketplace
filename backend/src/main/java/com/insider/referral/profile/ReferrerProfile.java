package com.insider.referral.profile;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

@Entity
@Table(name = "referrer_profiles")
@Getter @Setter @NoArgsConstructor
public class ReferrerProfile {
    public enum DisplayMode { PUBLIC, ANONYMOUS }
    public enum VerificationStatus { UNVERIFIED, PENDING_VERIFICATION, VERIFIED, VERIFICATION_REJECTED }
    public enum PayoutMode { DIRECT, PLATFORM }

    @Id
    private Long userId;
    private String fullName;
    /** Real photo, shown when the profile is public. */
    private Long photoFileId;
    /** Unique nickname shown when anonymous, e.g. "Ginger Cat". The real name is still required. */
    private String nickname;
    /** The picture shown with the nickname when anonymous. */
    private Long nickPhotoFileId;
    private Long companyId;
    private String roleTitle;
    /** Show the job title to job seekers. Off: they see only the company. */
    private boolean showRoleTitle = true;

    @Enumerated(EnumType.STRING)
    private DisplayMode displayMode = DisplayMode.PUBLIC;

    @Enumerated(EnumType.STRING)
    private VerificationStatus verificationStatus = VerificationStatus.UNVERIFIED;

    /** Reserved for the future "Verified Employee" work-email badge. */
    private String workEmail;
    private boolean workEmailVerified;

    @Enumerated(EnumType.STRING)
    private PayoutMode payoutMode = PayoutMode.DIRECT;

    private String instapayNumber;
    /** As InstaPay shows it, e.g. AHMED R**** J**** (see {@link InstapayName}). */
    private String instapayName;

    public boolean isVerified() { return verificationStatus == VerificationStatus.VERIFIED; }
}
