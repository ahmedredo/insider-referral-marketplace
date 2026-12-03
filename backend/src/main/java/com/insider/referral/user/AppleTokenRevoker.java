package com.insider.referral.user;

import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.security.KeyFactory;
import java.security.PrivateKey;
import java.security.spec.PKCS8EncodedKeySpec;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.Date;
import java.util.Map;
import java.util.stream.Collectors;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import com.fasterxml.jackson.databind.ObjectMapper;

import io.jsonwebtoken.Jwts;

/**
 * When someone who signed in with Apple deletes their account, Apple asks apps to revoke the tokens too
 * (https://developer.apple.com/documentation/sign_in_with_apple/revoke_tokens), so the app disappears from the
 * person's "Sign in with Apple" list. The app sends a fresh authorization code with the deletion; this exchanges it
 * for a refresh token and revokes that.
 * <p>
 * Needs the Sign in with Apple key from the developer account: {@code app.apple.team-id}, {@code app.apple.key-id},
 * {@code app.apple.private-key} (the .p8 file's text) and the app's client id (the first of
 * {@code app.apple.client-ids}, the bundle id). Without them this does nothing. Never fails the deletion: problems
 * are only logged.
 */
@Component
public class AppleTokenRevoker {
    private static final Logger log = LoggerFactory.getLogger(AppleTokenRevoker.class);
    private static final URI TOKEN_URL = URI.create("https://appleid.apple.com/auth/token");
    private static final URI REVOKE_URL = URI.create("https://appleid.apple.com/auth/revoke");

    private final String teamId, keyId, clientId;
    private final PrivateKey key;
    private final HttpClient http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build();
    private final ObjectMapper json = new ObjectMapper();

    public AppleTokenRevoker(@Value("${app.apple.team-id:}") String teamId, @Value("${app.apple.key-id:}") String keyId,
                             @Value("${app.apple.private-key:}") String privateKey, @Value("${app.apple.client-ids:}") String clientIds) {
        this.teamId = teamId == null ? "" : teamId.trim();
        this.keyId = keyId == null ? "" : keyId.trim();
        String first = clientIds == null ? "" : clientIds.split(",")[0].trim();
        this.clientId = first;
        this.key = parseKey(privateKey);
    }

    public boolean configured() {
        return key != null && !teamId.isEmpty() && !keyId.isEmpty() && !clientId.isEmpty();
    }

    /** Best effort: exchange the authorization code, then revoke the refresh token. */
    public void revoke(String authorizationCode) {
        if (!configured() || authorizationCode == null || authorizationCode.isBlank()) return;
        try {
            String secret = clientSecret();
            HttpResponse<String> tokenRes = post(TOKEN_URL, Map.of("client_id", clientId, "client_secret", secret,
                    "code", authorizationCode, "grant_type", "authorization_code"));
            if (tokenRes.statusCode() != 200) {
                log.warn("Apple token exchange for revocation failed: HTTP {}", tokenRes.statusCode());
                return;
            }
            var body = json.readTree(tokenRes.body());
            String token = body.path("refresh_token").asText(null);
            String hint = "refresh_token";
            if (token == null) {
                token = body.path("access_token").asText(null);
                hint = "access_token";
            }
            if (token == null) return;
            HttpResponse<String> revokeRes = post(REVOKE_URL, Map.of("client_id", clientId, "client_secret", secret,
                    "token", token, "token_type_hint", hint));
            if (revokeRes.statusCode() != 200) log.warn("Apple token revocation failed: HTTP {}", revokeRes.statusCode());
        } catch (Exception e) {
            log.warn("Apple token revocation failed: {}", e.getClass().getSimpleName());
        }
    }

    /** The client secret Apple wants: an ES256 JWT signed with our key, valid for five minutes. */
    String clientSecret() {
        Instant now = Instant.now();
        return Jwts.builder()
                .header().keyId(keyId).and()
                .issuer(teamId)
                .issuedAt(Date.from(now))
                .expiration(Date.from(now.plus(Duration.ofMinutes(5))))
                .audience().add("https://appleid.apple.com").and()
                .subject(clientId)
                .signWith(key, Jwts.SIG.ES256)
                .compact();
    }

    private HttpResponse<String> post(URI uri, Map<String, String> form) throws Exception {
        String body = form.entrySet().stream()
                .map(e -> URLEncoder.encode(e.getKey(), StandardCharsets.UTF_8) + "=" + URLEncoder.encode(e.getValue(), StandardCharsets.UTF_8))
                .collect(Collectors.joining("&"));
        return http.send(HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(10))
                .header("Content-Type", "application/x-www-form-urlencoded")
                .POST(HttpRequest.BodyPublishers.ofString(body)).build(), HttpResponse.BodyHandlers.ofString());
    }

    /** The .p8 file's text (PKCS#8 PEM); "\n" written as two characters in an env variable also works. */
    static PrivateKey parseKey(String pem) {
        if (pem == null || pem.isBlank()) return null;
        try {
            String b64 = pem.replace("\\n", "\n").replaceAll("-----[A-Z ]+-----", "").replaceAll("\\s", "");
            return KeyFactory.getInstance("EC").generatePrivate(new PKCS8EncodedKeySpec(Base64.getDecoder().decode(b64)));
        } catch (Exception e) {
            throw new IllegalStateException("APPLE_PRIVATE_KEY is not a valid .p8 key");
        }
    }
}
