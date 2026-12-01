package com.insider.referral.security;

import java.io.IOException;
import java.util.List;

import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;

import io.jsonwebtoken.JwtException;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

@Component
public class JwtAuthFilter extends OncePerRequestFilter {
    private final JwtService jwt;
    private final UserRepository users;

    public JwtAuthFilter(JwtService jwt, UserRepository users) {
        this.jwt = jwt;
        this.users = users;
    }

    @Override
    protected void doFilterInternal(HttpServletRequest req, HttpServletResponse res, FilterChain chain)
            throws ServletException, IOException {
        String header = req.getHeader("Authorization");
        if (header != null && header.startsWith("Bearer ")) {
            try {
                AuthPrincipal p = jwt.parse(header.substring(7));
                // Blocked users lose access immediately, not only when their token expires (spec 7).
                boolean active = users.findById(p.id()).map(u -> u.getStatus() == User.Status.ACTIVE).orElse(false);
                if (active) {
                    var auth = new UsernamePasswordAuthenticationToken(p, null,
                            p.roles().stream().map(r -> new SimpleGrantedAuthority("ROLE_" + r.name())).toList());
                    SecurityContextHolder.getContext().setAuthentication(auth);
                }
            } catch (JwtException | IllegalArgumentException ignored) {
                // unauthenticated; the security chain answers 401
            }
        }
        chain.doFilter(req, res);
    }
}
