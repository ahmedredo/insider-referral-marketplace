package com.insider.referral.profile;

import static org.assertj.core.api.Assertions.assertThat;

import java.lang.reflect.RecordComponent;
import java.util.Arrays;

import org.junit.jupiter.api.Test;

import com.fasterxml.jackson.databind.ObjectMapper;

/** Spec 13: anonymous referrers never expose name, photo, LinkedIn or user id to candidates. */
class PublicReferrerViewTest {

    private static ReferrerProfile profile(ReferrerProfile.DisplayMode mode) {
        ReferrerProfile p = new ReferrerProfile();
        p.setUserId(4242L);
        p.setFullName("Mona Secret-Name");
        p.setPhotoFileId(777L);
        p.setCompanyId(1L);
        p.setRoleTitle("Senior Backend Engineer");
        p.setDisplayMode(mode);
        p.setVerificationStatus(ReferrerProfile.VerificationStatus.VERIFIED);
        return p;
    }

    @Test
    void theJobTitleCanBeHidden() {
        ReferrerProfile p = profile(ReferrerProfile.DisplayMode.PUBLIC);
        p.setShowRoleTitle(false);
        PublicReferrerView v = PublicReferrerView.of(p, "Acme", "https://www.linkedin.com/in/mona-secret", ReferrerStats.EMPTY);
        assertThat(v.roleTitle()).isNull();
        assertThat(v.companyName()).isEqualTo("Acme");                       // the company is always shown
        assertThat(v.toString()).doesNotContain("Senior Backend Engineer");

        ReferrerProfile anon = profile(ReferrerProfile.DisplayMode.ANONYMOUS);
        anon.setShowRoleTitle(false);
        anon.setNickname(null);
        assertThat(PublicReferrerView.of(anon, "Acme", null, ReferrerStats.EMPTY).displayName()).isEqualTo("Anonymous referrer");
    }

    @Test
    void anonymousHidesIdentity() throws Exception {
        PublicReferrerView v = PublicReferrerView.of(profile(ReferrerProfile.DisplayMode.ANONYMOUS), "Acme",
                "https://www.linkedin.com/in/mona-secret", ReferrerStats.EMPTY);

        assertThat(v.anonymous()).isTrue();
        assertThat(v.displayName()).isEqualTo("Anonymous Senior Backend Engineer");
        assertThat(v.photoFileId()).isNull();
        assertThat(v.linkedinUrl()).isNull();
        assertThat(v.companyName()).isEqualTo("Acme");
        assertThat(v.roleTitle()).isEqualTo("Senior Backend Engineer");
        assertThat(v.verifiedProfile()).isTrue();

        String json = new ObjectMapper().writeValueAsString(v);
        assertThat(json).doesNotContain("Mona").doesNotContain("Secret").doesNotContain("mona-secret")
                .doesNotContain("4242").doesNotContain("777");
    }

    @Test
    void anonymousShowsNicknameAndNicknamePicture() throws Exception {
        ReferrerProfile p = profile(ReferrerProfile.DisplayMode.ANONYMOUS);
        p.setNickname("Ginger Cat");
        p.setNickPhotoFileId(888L);
        PublicReferrerView v = PublicReferrerView.of(p, "Acme", "https://www.linkedin.com/in/mona-secret", ReferrerStats.EMPTY);
        assertThat(v.displayName()).isEqualTo("Ginger Cat");
        assertThat(v.photoFileId()).isEqualTo(888L);
        String json = new ObjectMapper().writeValueAsString(v);
        assertThat(json).doesNotContain("Mona").doesNotContain("777").doesNotContain("mona-secret");
    }

    @Test
    void publicShowsIdentity() {
        PublicReferrerView v = PublicReferrerView.of(profile(ReferrerProfile.DisplayMode.PUBLIC), "Acme",
                "https://www.linkedin.com/in/mona-secret", ReferrerStats.EMPTY);
        assertThat(v.anonymous()).isFalse();
        assertThat(v.displayName()).isEqualTo("Mona Secret-Name");
        assertThat(v.photoFileId()).isEqualTo(777L);
        // LinkedIn is for checking the account only, never shown to job seekers
        assertThat(v.linkedinUrl()).isNull();
    }

    @Test
    void viewHasNoUserIdField() {
        assertThat(Arrays.stream(PublicReferrerView.class.getRecordComponents()).map(RecordComponent::getName))
                .doesNotContain("userId", "id", "referrerId", "email", "phone", "instapayNumber", "instapayName");
    }
}
