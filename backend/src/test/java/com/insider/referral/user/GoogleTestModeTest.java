package com.insider.referral.user;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;

import com.insider.referral.common.ApiException;

/** GOOGLE_TEST_MODE: simulated Google sign-in for local-network testing, only without a real client id. */
class GoogleTestModeTest {
    @Test
    void acceptsDevTokensOnlyInTestMode() {
        var test = new GoogleTokenVerifier.Default("", true);
        assertThat(test.enabled()).isTrue();
        assertThat(test.clientId()).isEqualTo("dev");
        var id = test.verify("dev:Sara.Ali@Gmail.com|Sara Ali");
        assertThat(id.email()).isEqualTo("sara.ali@gmail.com");
        assertThat(id.name()).isEqualTo("Sara Ali");
        assertThat(id.subject()).isEqualTo("dev-sara.ali@gmail.com");
        assertThatThrownBy(() -> test.verify("dev:not-an-email|X")).isInstanceOf(ApiException.class);
        assertThatThrownBy(() -> test.verify("a-real-google-token")).isInstanceOf(ApiException.class);

        var off = new GoogleTokenVerifier.Default("", false);
        assertThat(off.enabled()).isFalse();
        assertThat(off.clientId()).isNull();
        assertThatThrownBy(() -> off.verify("dev:sara@gmail.com|Sara")).isInstanceOf(ApiException.class);

        // a real client id wins: test mode is ignored
        var real = new GoogleTokenVerifier.Default("123.apps.googleusercontent.com", true);
        assertThat(real.clientId()).isEqualTo("123.apps.googleusercontent.com");
        assertThatThrownBy(() -> real.verify("dev:sara@gmail.com|Sara")).isInstanceOf(ApiException.class);
    }
}
