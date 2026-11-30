package com.insider.referral.user;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;

import com.insider.referral.common.ApiException;

class NormalizersTest {

    @Test
    void linkedinVariantsCollapseToOneKey() {
        String expected = "linkedin.com/in/john-doe";
        assertThat(Normalizers.linkedin("https://www.linkedin.com/in/John-Doe/")).isEqualTo(expected);
        assertThat(Normalizers.linkedin("http://linkedin.com/in/john-doe?trk=abc")).isEqualTo(expected);
        assertThat(Normalizers.linkedin("eg.linkedin.com/in/john-doe#x")).isEqualTo(expected);
        assertThat(Normalizers.linkedin("  LINKEDIN.COM/in/john-doe  ")).isEqualTo(expected);
    }

    @Test
    void linkedinRejectsOtherUrls() {
        assertThatThrownBy(() -> Normalizers.linkedin("https://example.com/in/john")).isInstanceOf(ApiException.class);
        assertThatThrownBy(() -> Normalizers.linkedin("https://linkedin.com/feed")).isInstanceOf(ApiException.class);
    }

    @Test
    void usernamesAreLowercaseAndChecked() {
        assertThat(Normalizers.validUsername("  Ahmed.Hisham_1 ")).isEqualTo("ahmed.hisham_1");
        assertThat(Normalizers.validUsername("abc")).isEqualTo("abc");
        assertThat(Normalizers.validUsername("a".repeat(30))).hasSize(30);
        for (String bad : new String[] {"ab", "a".repeat(31), ".ahmed", "ahmed.", "ahmed hisham", "ahmed@x.com", "أحمد", "ah-med", ""}) {
            assertThatThrownBy(() -> Normalizers.validUsername(bad)).as(bad)
                    .isInstanceOf(ApiException.class).hasFieldOrPropertyWithValue("code", "INVALID_USERNAME");
        }
        assertThatThrownBy(() -> Normalizers.validUsername(null)).isInstanceOf(ApiException.class);
    }
}
