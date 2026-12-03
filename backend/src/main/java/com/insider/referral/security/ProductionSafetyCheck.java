package com.insider.referral.security;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

/**
 * Refuses to start a production setup (HTTPS cookies on) that still uses the development JWT secret
 * from application.yml: anyone who read the public repository could sign their own admin tokens.
 * Also refuses simulated Google / Apple sign-in (GOOGLE_TEST_MODE, APPLE_TEST_MODE) there: anyone could sign in as anyone.
 */
@Component
public class ProductionSafetyCheck {
    static final String DEV_SECRET_PREFIX = "dev-only-secret";

    public ProductionSafetyCheck(@Value("${app.cookie.secure:false}") boolean secureCookies,
                                 @Value("${app.jwt.secret}") String jwtSecret,
                                 @Value("${app.google.test-mode:false}") boolean googleTestMode,
                                 @Value("${app.verification.test-auto-approve:false}") boolean verificationAutoApprove,
                                 @Value("${app.apple.test-mode:false}") boolean appleTestMode) {
        check(secureCookies, jwtSecret);
        if (secureCookies && googleTestMode) {
            throw new IllegalStateException("GOOGLE_TEST_MODE simulates Google sign-in: never turn it on in production");
        }
        if (secureCookies && appleTestMode) {
            throw new IllegalStateException("APPLE_TEST_MODE simulates Sign in with Apple: never turn it on in production");
        }
        if (secureCookies && verificationAutoApprove) {
            throw new IllegalStateException("VERIFICATION_TEST_AUTO_APPROVE skips the LinkedIn and work checks: never turn it on in production");
        }
    }

    static void check(boolean secureCookies, String jwtSecret) {
        if (secureCookies && jwtSecret.startsWith(DEV_SECRET_PREFIX)) {
            throw new IllegalStateException("JWT_SECRET is the development default: set a random secret (48+ chars) in production");
        }
    }
}
