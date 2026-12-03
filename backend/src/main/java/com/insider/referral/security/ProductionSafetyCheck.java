package com.insider.referral.security;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

/**
 * Refuses to start a production setup (HTTPS cookies on) that still uses the development JWT secret
 * from application.yml: anyone who read the public repository could sign their own admin tokens.
 */
@Component
public class ProductionSafetyCheck {
    static final String DEV_SECRET_PREFIX = "dev-only-secret";

    public ProductionSafetyCheck(@Value("${app.cookie.secure:false}") boolean secureCookies,
                                 @Value("${app.jwt.secret}") String jwtSecret) {
        check(secureCookies, jwtSecret);
    }

    static void check(boolean secureCookies, String jwtSecret) {
        if (secureCookies && jwtSecret.startsWith(DEV_SECRET_PREFIX)) {
            throw new IllegalStateException("JWT_SECRET is the development default: set a random secret (48+ chars) in production");
        }
    }
}
