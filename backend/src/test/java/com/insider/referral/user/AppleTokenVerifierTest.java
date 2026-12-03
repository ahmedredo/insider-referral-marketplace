package com.insider.referral.user;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.PrivateKey;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Base64;
import java.util.Date;
import java.util.Map;
import java.util.Set;

import org.junit.jupiter.api.Test;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.insider.referral.common.ApiException;

import io.jsonwebtoken.Claims;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Jwks;

/** Real signatures: tokens signed with a local RSA key standing in for Apple's. */
class AppleTokenVerifierTest {
    static final String BUNDLE = "com.insider.insiderReferral";
    static final Instant NOW = Instant.parse("2026-12-03T10:00:00Z");
    final KeyPair apple = rsa();
    final KeyPair other = rsa();
    final AppleTokenVerifier verifier = new AppleTokenVerifier.Default(Set.of(BUNDLE), false,
            kid -> "key-1".equals(kid) ? apple.getPublic() : null, Clock.fixed(NOW, ZoneOffset.UTC));

    @Test
    void acceptsAValidToken() {
        var id = verifier.verify(token(apple.getPrivate(), "key-1", "https://appleid.apple.com", BUNDLE, NOW.plusSeconds(600),
                Map.of("email", "Abc@PrivateRelay.AppleID.com", "email_verified", "true", "is_private_email", "true")));
        assertThat(id.subject()).isEqualTo("001234.abcd");
        assertThat(id.email()).isEqualTo("abc@privaterelay.appleid.com");
    }

    @Test
    void refusesWrongAudienceIssuerKeyOrExpiry() {
        Map<String, Object> email = Map.of("email", "a@b.com", "email_verified", true);
        assertInvalid(token(apple.getPrivate(), "key-1", "https://appleid.apple.com", "com.someone.else", NOW.plusSeconds(600), email));
        assertInvalid(token(apple.getPrivate(), "key-1", "https://evil.example", BUNDLE, NOW.plusSeconds(600), email));
        assertInvalid(token(other.getPrivate(), "key-1", "https://appleid.apple.com", BUNDLE, NOW.plusSeconds(600), email));
        assertInvalid(token(apple.getPrivate(), "key-2", "https://appleid.apple.com", BUNDLE, NOW.plusSeconds(600), email));
        assertInvalid(token(apple.getPrivate(), "key-1", "https://appleid.apple.com", BUNDLE, NOW.minusSeconds(600), email));
        assertInvalid("not-a-jwt");
        assertInvalid("dev:someone@example.com|Someone"); // test-mode tokens only work in test mode
    }

    @Test
    void needsAVerifiedEmail() {
        assertThatThrownBy(() -> verifier.verify(token(apple.getPrivate(), "key-1", "https://appleid.apple.com", BUNDLE,
                NOW.plusSeconds(600), Map.of()))).isInstanceOf(ApiException.class).hasFieldOrPropertyWithValue("code", "APPLE_EMAIL_MISSING");
        assertThatThrownBy(() -> verifier.verify(token(apple.getPrivate(), "key-1", "https://appleid.apple.com", BUNDLE,
                NOW.plusSeconds(600), Map.of("email", "a@b.com", "email_verified", "false"))))
                .isInstanceOf(ApiException.class).hasFieldOrPropertyWithValue("code", "APPLE_EMAIL_NOT_VERIFIED");
    }

    @Test
    void offWithoutClientIdsAndTestModeOnlyWithout() {
        var off = new AppleTokenVerifier.Default("", false);
        assertThat(off.enabled()).isFalse();
        assertThatThrownBy(() -> off.verify("x")).hasFieldOrPropertyWithValue("code", "APPLE_DISABLED");

        var test = new AppleTokenVerifier.Default("", true);
        assertThat(test.enabled()).isTrue();
        assertThat(test.simulated()).isTrue();
        assertThat(test.verify("dev:Sara@Example.com|Sara").email()).isEqualTo("sara@example.com");

        // client ids win over test mode
        var real = new AppleTokenVerifier.Default(BUNDLE + ", com.insider.web", true);
        assertThat(real.simulated()).isFalse();
        assertThat(real.enabled()).isTrue();
    }

    @Test
    void readsApplesKeySet() throws Exception {
        String jwk = new ObjectMapper().writeValueAsString(Jwks.builder().key((java.security.interfaces.RSAPublicKey) apple.getPublic())
                .id("key-1").build());
        var keys = AppleTokenVerifier.AppleKeys.parseKeys("{\"keys\":[" + jwk + "]}");
        assertThat(keys).containsKey("key-1");
        assertThat(keys.get("key-1").getEncoded()).isEqualTo(apple.getPublic().getEncoded());
    }

    @Test
    void revokerSignsAClientSecretWithTheP8Key() throws Exception {
        KeyPairGenerator g = KeyPairGenerator.getInstance("EC");
        g.initialize(256);
        KeyPair ec = g.generateKeyPair();
        String pem = "-----BEGIN PRIVATE KEY-----\\n" + Base64.getEncoder().encodeToString(ec.getPrivate().getEncoded())
                + "\\n-----END PRIVATE KEY-----";
        var revoker = new AppleTokenRevoker("TEAM123456", "KEY1234567", pem, BUNDLE + ",com.insider.web");
        assertThat(revoker.configured()).isTrue();
        Claims c = Jwts.parser().verifyWith(ec.getPublic()).build().parseSignedClaims(revoker.clientSecret()).getPayload();
        assertThat(c.getIssuer()).isEqualTo("TEAM123456");
        assertThat(c.getSubject()).isEqualTo(BUNDLE);
        assertThat(c.getAudience()).containsExactly("https://appleid.apple.com");

        assertThat(new AppleTokenRevoker("", "", "", BUNDLE).configured()).isFalse();
    }

    private void assertInvalid(String token) {
        assertThatThrownBy(() -> verifier.verify(token)).isInstanceOf(ApiException.class)
                .hasFieldOrPropertyWithValue("code", "APPLE_TOKEN_INVALID");
    }

    private static String token(PrivateKey key, String kid, String iss, String aud, Instant exp, Map<String, Object> claims) {
        return Jwts.builder().header().keyId(kid).and()
                .issuer(iss).audience().add(aud).and().subject("001234.abcd")
                .issuedAt(Date.from(exp.minus(Duration.ofMinutes(10)))).expiration(Date.from(exp))
                .claims(claims)
                .signWith(key, Jwts.SIG.RS256).compact();
    }

    private static KeyPair rsa() {
        try {
            KeyPairGenerator g = KeyPairGenerator.getInstance("RSA");
            g.initialize(2048);
            return g.generateKeyPair();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }
}
