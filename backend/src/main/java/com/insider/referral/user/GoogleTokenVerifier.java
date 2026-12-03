package com.insider.referral.user;

import java.util.Map;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;

import com.google.api.client.json.webtoken.JsonWebSignature;
import com.google.auth.oauth2.TokenVerifier;
import com.insider.referral.common.ApiException;

/**
 * Checks a Google Sign-In ID token: Google's signature, expiry, issuer, and that it was issued for
 * our OAuth client id ({@code app.google.client-id}). Without a client id Google sign-in is off.
 * <p>
 * Test mode ({@code app.google.test-mode=true}, env GOOGLE_TEST_MODE, only with no client id): Google is simulated
 * for testing on a local network. The config endpoint returns the client id {@code "dev"}, the apps ask for any email
 * and name, and the "ID token" is {@code dev:<email>|<name>}. Anyone can then sign in as any email, so the server
 * refuses to start with it when HTTPS cookies are on (see ProductionSafetyCheck).
 */
public interface GoogleTokenVerifier {
    record GoogleIdentity(String subject, String email, String name) {}

    boolean enabled();

    String clientId();

    GoogleIdentity verify(String idToken);

    @Component
    class Default implements GoogleTokenVerifier {
        private static final java.util.Set<String> ISSUERS = java.util.Set.of("accounts.google.com", "https://accounts.google.com");
        static final String TEST_CLIENT_ID = "dev";
        private final String clientId;
        private final TokenVerifier verifier;
        private final boolean testMode;

        public Default(String clientId) { this(clientId, false); }

        @org.springframework.beans.factory.annotation.Autowired
        public Default(@Value("${app.google.client-id:}") String clientId, @Value("${app.google.test-mode:false}") boolean testMode) {
            this.clientId = clientId == null ? "" : clientId.trim();
            this.verifier = this.clientId.isEmpty() ? null
                    : TokenVerifier.newBuilder().setAudience(this.clientId).build();
            this.testMode = testMode && this.clientId.isEmpty();
            if (this.testMode) System.out.println("[test] Google sign-in is SIMULATED (GOOGLE_TEST_MODE): any email signs in");
        }

        @Override public boolean enabled() { return verifier != null || testMode; }

        @Override public String clientId() { return testMode ? TEST_CLIENT_ID : verifier != null ? clientId : null; }

        @Override
        public GoogleIdentity verify(String idToken) {
            if (testMode) return testIdentity(idToken);
            if (!enabled()) throw ApiException.badRequest("GOOGLE_DISABLED", "Google sign-in is not configured");
            JsonWebSignature jws;
            try {
                jws = verifier.verify(idToken);
            } catch (TokenVerifier.VerificationException | RuntimeException e) {
                throw invalid();
            }
            if (!ISSUERS.contains(jws.getPayload().getIssuer())) throw invalid();
            Map<String, Object> p = jws.getPayload();
            Object verified = p.get("email_verified");
            String email = (String) p.get("email");
            if (email == null || !(Boolean.TRUE.equals(verified) || "true".equals(verified))) {
                throw ApiException.badRequest("GOOGLE_EMAIL_NOT_VERIFIED", "Your Google email is not verified");
            }
            return new GoogleIdentity(jws.getPayload().getSubject(), email, (String) p.get("name"));
        }

        /** Test mode: {@code dev:<email>|<name>}. */
        private static GoogleIdentity testIdentity(String idToken) {
            if (idToken == null || !idToken.startsWith("dev:")) throw invalid();
            String rest = idToken.substring(4);
            int bar = rest.indexOf('|');
            String email = (bar < 0 ? rest : rest.substring(0, bar)).trim().toLowerCase(java.util.Locale.ROOT);
            String name = bar < 0 ? null : rest.substring(bar + 1).trim();
            if (!email.contains("@") || email.indexOf('@') != email.lastIndexOf('@') || email.chars().anyMatch(Character::isWhitespace)
                    || email.indexOf('.', email.indexOf('@')) < 0) {
                throw ApiException.badRequest("GOOGLE_TOKEN_INVALID", "Enter an email address");
            }
            return new GoogleIdentity("dev-" + email, email, name == null || name.isEmpty() ? null : name);
        }

        private static ApiException invalid() {
            return new ApiException(HttpStatus.UNAUTHORIZED, "GOOGLE_TOKEN_INVALID", "Google sign-in failed, try again");
        }
    }
}
