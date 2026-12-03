package com.insider.referral.user;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.security.Key;
import java.security.PublicKey;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Arrays;
import java.util.Collection;
import java.util.Date;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Collectors;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;

import com.insider.referral.common.ApiException;

import io.jsonwebtoken.Claims;
import io.jsonwebtoken.Header;
import io.jsonwebtoken.JwsHeader;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.LocatorAdapter;
import io.jsonwebtoken.security.Jwk;
import io.jsonwebtoken.security.JwkSet;
import io.jsonwebtoken.security.Jwks;

/**
 * Checks a Sign in with Apple identity token (a JWT): signed by one of Apple's published keys
 * (https://appleid.apple.com/auth/keys), issuer {@code https://appleid.apple.com}, not expired, and issued for one of
 * our client ids ({@code app.apple.client-ids}: the iOS bundle id, plus a Services ID if the website ever offers it).
 * Without client ids Sign in with Apple is off.
 * <p>
 * Apple puts no name in the token (the app gets it once, on the first sign-in, and sends it as {@code fullName}).
 * The email can be a private relay address ({@code ...@privaterelay.appleid.com}); Apple has verified it either way.
 * <p>
 * Test mode ({@code app.apple.test-mode=true}, env APPLE_TEST_MODE, only with no client ids): Apple is simulated like
 * Google's test mode. The "identity token" is {@code dev:<email>|<name>}. Refused in production by ProductionSafetyCheck.
 */
public interface AppleTokenVerifier {
    record AppleIdentity(String subject, String email, String name) {}

    boolean enabled();

    /** True when Apple is simulated (the apps then ask for an email instead of opening Apple's sheet). */
    boolean simulated();

    AppleIdentity verify(String identityToken);

    /** Apple's public keys by key id. */
    interface KeySource {
        PublicKey key(String kid);
    }

    @Component
    class Default implements AppleTokenVerifier {
        static final String ISSUER = "https://appleid.apple.com";
        private final Set<String> clientIds;
        private final boolean testMode;
        private final KeySource keys;
        private final Clock clock;

        @Autowired
        public Default(@Value("${app.apple.client-ids:}") String clientIds, @Value("${app.apple.test-mode:false}") boolean testMode) {
            this(parse(clientIds), testMode, new AppleKeys(), Clock.systemUTC());
        }

        public Default(Set<String> clientIds, boolean testMode, KeySource keys, Clock clock) {
            this.clientIds = clientIds;
            this.testMode = testMode && clientIds.isEmpty();
            this.keys = keys;
            this.clock = clock;
            if (this.testMode) System.out.println("[test] Sign in with Apple is SIMULATED (APPLE_TEST_MODE): any email signs in");
        }

        static Set<String> parse(String csv) {
            if (csv == null) return Set.of();
            return Arrays.stream(csv.split(",")).map(String::trim).filter(s -> !s.isEmpty()).collect(Collectors.toUnmodifiableSet());
        }

        @Override public boolean enabled() { return testMode || !clientIds.isEmpty(); }

        @Override public boolean simulated() { return testMode; }

        @Override
        public AppleIdentity verify(String identityToken) {
            if (testMode) return testIdentity(identityToken);
            if (!enabled()) throw ApiException.badRequest("APPLE_DISABLED", "Sign in with Apple is not configured");
            Claims c;
            try {
                c = Jwts.parser()
                        .keyLocator(new LocatorAdapter<Key>() {
                            @Override protected Key locate(JwsHeader header) {
                                return keys.key(header.getKeyId());
                            }
                            @Override protected Key doLocate(Header header) { return null; }
                        })
                        .requireIssuer(ISSUER)
                        .clockSkewSeconds(60)
                        .clock(() -> Date.from(clock.instant()))
                        .build()
                        .parseSignedClaims(identityToken)
                        .getPayload();
            } catch (RuntimeException e) {
                throw invalid();
            }
            Collection<String> aud = c.getAudience();
            if (aud == null || aud.stream().noneMatch(clientIds::contains)) throw invalid();
            String sub = c.getSubject();
            if (sub == null || sub.isBlank()) throw invalid();
            String email = c.get("email", String.class);
            Object verified = c.get("email_verified");
            if (email == null || email.isBlank()) {
                // only when the person hid it and Apple sent nothing: we need an address for the account
                throw ApiException.badRequest("APPLE_EMAIL_MISSING", "Share an email address with us to sign in with Apple");
            }
            if (!(Boolean.TRUE.equals(verified) || "true".equals(verified))) {
                throw ApiException.badRequest("APPLE_EMAIL_NOT_VERIFIED", "Your Apple email is not verified");
            }
            return new AppleIdentity(sub, email.trim().toLowerCase(Locale.ROOT), null);
        }

        /** Test mode: {@code dev:<email>|<name>}. */
        private static AppleIdentity testIdentity(String token) {
            if (token == null || !token.startsWith("dev:")) throw invalid();
            String rest = token.substring(4);
            int bar = rest.indexOf('|');
            String email = (bar < 0 ? rest : rest.substring(0, bar)).trim().toLowerCase(Locale.ROOT);
            String name = bar < 0 ? null : rest.substring(bar + 1).trim();
            if (!email.contains("@") || email.indexOf('@') != email.lastIndexOf('@') || email.chars().anyMatch(Character::isWhitespace)
                    || email.indexOf('.', email.indexOf('@')) < 0) {
                throw ApiException.badRequest("APPLE_TOKEN_INVALID", "Enter an email address");
            }
            return new AppleIdentity("dev-apple-" + email, email, name == null || name.isEmpty() ? null : name);
        }

        private static ApiException invalid() {
            return new ApiException(HttpStatus.UNAUTHORIZED, "APPLE_TOKEN_INVALID", "Sign in with Apple failed, try again");
        }
    }

    /**
     * Apple's key set, fetched on first use and cached for a day. An unknown key id (Apple rotated keys) refetches,
     * at most once a minute.
     */
    class AppleKeys implements KeySource {
        static final URI KEYS_URL = URI.create("https://appleid.apple.com/auth/keys");
        private final HttpClient http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build();
        private final Map<String, PublicKey> cache = new ConcurrentHashMap<>();
        private volatile Instant fetchedAt = Instant.EPOCH;

        @Override
        public PublicKey key(String kid) {
            if (kid == null) return null;
            Instant now = Instant.now();
            PublicKey k = cache.get(kid);
            boolean stale = fetchedAt.plus(Duration.ofDays(1)).isBefore(now);
            if ((k == null && fetchedAt.plus(Duration.ofMinutes(1)).isBefore(now)) || stale) {
                synchronized (this) {
                    if (fetchedAt.plus(Duration.ofMinutes(1)).isBefore(Instant.now())) refresh();
                }
                k = cache.get(kid);
            }
            return k;
        }

        private void refresh() {
            try {
                HttpResponse<String> res = http.send(HttpRequest.newBuilder(KEYS_URL).timeout(Duration.ofSeconds(5)).GET().build(),
                        HttpResponse.BodyHandlers.ofString());
                if (res.statusCode() != 200) return;
                Map<String, PublicKey> fresh = parseKeys(res.body());
                if (fresh.isEmpty()) return;
                cache.clear();
                cache.putAll(fresh);
                fetchedAt = Instant.now();
            } catch (Exception e) {
                // Apple unreachable: keep the old keys; the token fails to verify if its key isn't among them
            }
        }

        static Map<String, PublicKey> parseKeys(String json) {
            JwkSet set = Jwks.setParser().ignoreUnsupported(true).build().parse(json);
            Map<String, PublicKey> out = new java.util.HashMap<>();
            for (Jwk<?> jwk : set) {
                if (jwk.getId() != null && jwk.toKey() instanceof PublicKey pk) out.put(jwk.getId(), pk);
            }
            return out;
        }
    }
}
