package com.insider.referral.security;

import java.util.Set;

import com.insider.referral.user.Role;

/**
 * The authenticated caller, injected with @AuthenticationPrincipal. {@code roles} is every role the account
 * holds (a person can be both a job seeker and a referrer at once); {@code role} is the one they use by
 * default, e.g. for which home page to show.
 */
public record AuthPrincipal(Long id, Role role, Set<Role> roles) {
    public AuthPrincipal {
        roles = roles == null || roles.isEmpty() ? Set.of(role) : Set.copyOf(roles);
    }

    public AuthPrincipal(Long id, Role role) { this(id, role, Set.of(role)); }

    public boolean isAdmin() { return roles.contains(Role.ADMIN); }

    public boolean has(Role r) { return roles.contains(r); }
}
