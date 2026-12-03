package com.insider.referral.security;

import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;

class ProductionSafetyCheckTest {
    private static final String DEV = "dev-only-secret-change-me-dev-only-secret-change-me";

    @Test
    void productionRefusesTheDevSecret() {
        assertThatThrownBy(() -> ProductionSafetyCheck.check(true, DEV)).isInstanceOf(IllegalStateException.class);
    }

    @Test
    void devAndRealSecretsStart() {
        assertThatCode(() -> ProductionSafetyCheck.check(false, DEV)).doesNotThrowAnyException();
        assertThatCode(() -> ProductionSafetyCheck.check(true, "a-real-random-secret-of-enough-length-0123456789")).doesNotThrowAnyException();
    }

    @Test
    void productionRefusesSimulatedGoogle() {
        String real = "a-real-random-secret-of-enough-length-0123456789";
        assertThatThrownBy(() -> new ProductionSafetyCheck(true, real, true, false, false)).isInstanceOf(IllegalStateException.class);
        assertThatCode(() -> new ProductionSafetyCheck(false, DEV, true, false, false)).doesNotThrowAnyException();
    }

    @Test
    void productionRefusesAutoApprovedChecks() {
        String real = "a-real-random-secret-of-enough-length-0123456789";
        assertThatThrownBy(() -> new ProductionSafetyCheck(true, real, false, true, false)).isInstanceOf(IllegalStateException.class);
        assertThatCode(() -> new ProductionSafetyCheck(true, real, false, false, false)).doesNotThrowAnyException();
        assertThatCode(() -> new ProductionSafetyCheck(false, DEV, true, true, false)).doesNotThrowAnyException();
    }

    @Test
    void productionRefusesSimulatedApple() {
        String real = "a-real-random-secret-of-enough-length-0123456789";
        assertThatThrownBy(() -> new ProductionSafetyCheck(true, real, false, false, true)).isInstanceOf(IllegalStateException.class);
        assertThatCode(() -> new ProductionSafetyCheck(false, DEV, false, false, true)).doesNotThrowAnyException();
    }
}
