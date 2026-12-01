package com.insider.referral.profile;

import java.math.BigDecimal;
import java.util.List;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public final class ProfileDtos {
    private ProfileDtos() {}

    /** {@code cvs}: links to the job seeker's CVs; they pick one for each request. */
    public record CandidateProfileDto(Long userId, String fullName, Long photoFileId, int pointsBalance, List<CvDto> cvs) {}

    public record CvDto(Long id, String label, String url, java.time.Instant createdAt) {}

    /** A CV link: a name ("Backend Engineer") and a full https:// link, e.g. a Google Drive share link. */
    public record SaveCv(@NotBlank @Size(max = 80) String label, @NotBlank @Size(max = 1024) String url) {}

    /** Real name and photo, the same as on LinkedIn. */
    public record UpdateCandidateProfile(@Size(min = 1, max = 255) String fullName, Long photoFileId) {}

    public record InterestDto(@Size(max = 64) String roleCategory, Long companyId,
                              @Size(max = 32) String seniority, @Size(max = 128) String location) {}

    public record ReplaceInterests(@NotNull @Size(max = 20) List<@Valid InterestDto> interests) {}

    /** The referrer's own view: includes private fields. Never returned to candidates. */
    public record ReferrerProfileDto(Long userId, String fullName, Long photoFileId, String nickname, Long nickPhotoFileId,
                                     Long companyId, String companyName,
                                     String roleTitle, ReferrerProfile.DisplayMode displayMode,
                                     ReferrerProfile.VerificationStatus verificationStatus,
                                     ReferrerProfile.PayoutMode payoutMode, String instapayNumber,
                                     ReferrerStats stats) {}

    /** {@code fullName}: the real name, as on LinkedIn. {@code nickname}: unique, shown when anonymous. */
    public record UpdateReferrerProfile(@Size(min = 1, max = 255) String fullName, Long photoFileId,
                                        @Size(max = 40) String nickname, Long nickPhotoFileId,
                                        ReferrerProfile.DisplayMode displayMode,
                                        ReferrerProfile.PayoutMode payoutMode,
                                        @Pattern(regexp = "^[0-9a-zA-Z@._+-]{4,64}$") String instapayNumber) {}

    public record PayoutPreview(BigDecimal price, BigDecimal directCommissionPct, BigDecimal directNet,
                                BigDecimal platformCommissionPct, BigDecimal platformNet) {}
}
