package com.insider.referral.security;

import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Date;

import javax.crypto.SecretKey;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import com.insider.referral.user.Role;

import io.jsonwebtoken.Claims;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;

@Service
public class JwtService {
    private final SecretKey key;
    private final Duration accessTtl;
    private final Clock clock;

    public JwtService(@Value("${app.jwt.secret}") String secret,
                      @Value("${app.jwt.access-ttl}") Duration accessTtl,
                      Clock clock) {
        if (secret.length() < 32) throw new IllegalStateException("app.jwt.secret must be at least 32 chars");
        this.key = Keys.hmacShaKeyFor(secret.getBytes(StandardCharsets.UTF_8));
        this.accessTtl = accessTtl;
        this.clock = clock;
    }

    public String issueAccessToken(Long userId, Role role) {
        return issueAccessToken(userId, role, java.util.List.of(role));
    }

    /** {@code role}: the default one; {@code roles}: every role the account holds (it can be both sides). */
    public String issueAccessToken(Long userId, Role role, java.util.Collection<Role> roles) {
        Instant now = Instant.now(clock);
        return Jwts.builder()
                .subject(String.valueOf(userId))
                .claim("role", role.name())
                .claim("roles", roles.stream().map(Role::name).toList())
                .issuedAt(Date.from(now))
                .expiration(Date.from(now.plus(accessTtl)))
                .signWith(key)
                .compact();
    }

    public long accessTtlSeconds() { return accessTtl.toSeconds(); }

    /** @throws io.jsonwebtoken.JwtException when invalid or expired */
    public AuthPrincipal parse(String token) {
        Claims c = Jwts.parser().verifyWith(key).clock(() -> Date.from(Instant.now(clock))).build()
                .parseSignedClaims(token).getPayload();
        Role role = Role.valueOf(c.get("role", String.class));
        java.util.Set<Role> roles = new java.util.HashSet<>();
        if (c.get("roles") instanceof java.util.Collection<?> list) list.forEach(x -> roles.add(Role.valueOf(String.valueOf(x))));
        roles.add(role);
        return new AuthPrincipal(Long.valueOf(c.getSubject()), role, roles);
    }
}
