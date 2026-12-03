package com.insider.referral.user;

import java.time.Clock;
import java.time.Instant;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.AuditService;

/**
 * Who may be an admin. Admins sign in with Google: an email is an admin email when it is in {@code ADMIN_EMAILS}
 * (comma-separated, server config) or has a pending invite from an existing admin. Nobody becomes an admin by
 * signing up, and an existing non-admin account is never promoted silently.
 */
@Service
public class AdminAccessService {
    public record InviteDto(Long id, String email, Long invitedById, String invitedBy, Instant createdAt) {}
    public record CreateInvite(String email) {}

    private final Set<String> listed;
    private final AdminInviteRepository invites;
    private final UserRepository users;
    private final AuditService audit;
    private final Clock clock;

    public AdminAccessService(@Value("${app.admin.emails:}") String adminEmails, AdminInviteRepository invites,
                              UserRepository users, AuditService audit, Clock clock) {
        this.listed = Arrays.stream(adminEmails == null ? new String[0] : adminEmails.split(","))
                .map(String::trim).filter(s -> !s.isEmpty()).map(s -> s.toLowerCase(Locale.ROOT)).collect(Collectors.toUnmodifiableSet());
        this.invites = invites;
        this.users = users;
        this.audit = audit;
        this.clock = clock;
    }

    /** A Google-verified email that should sign in as an admin. */
    public boolean isAdminEmail(String email) {
        if (email == null) return false;
        String e = email.trim().toLowerCase(Locale.ROOT);
        return listed.contains(e) || invites.findByEmailIgnoreCaseAndAcceptedAtIsNull(e).isPresent();
    }

    /** The new admin account was made from this email: its invite (if any) is used up. */
    void accepted(String email, Long userId) {
        invites.findByEmailIgnoreCaseAndAcceptedAtIsNull(email).ifPresentOrElse(i -> {
            i.setAcceptedAt(Instant.now(clock));
            i.setAcceptedUserId(userId);
            audit.log(i.getInvitedBy(), "ADMIN_INVITE_ACCEPTED", "user", userId, Map.of("email", email, "inviteId", i.getId()));
        }, () -> audit.log(userId, "ADMIN_JOINED_FROM_CONFIG", "user", userId, Map.of("email", email)));
    }

    public List<InviteDto> pending() {
        return invites.findByAcceptedAtIsNullOrderByCreatedAtDesc().stream().map(this::dto).toList();
    }

    @Transactional
    public InviteDto invite(Long adminId, String rawEmail) {
        String email = Normalizers.email(rawEmail);
        if (email == null || !email.matches("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")) {
            throw ApiException.badRequest("INVALID_EMAIL", "Enter a valid email address");
        }
        var existing = users.findByEmailIgnoreCase(email);
        if (existing.isPresent()) {
            if (existing.get().getRole() == Role.ADMIN) throw ApiException.conflict("ALREADY_ADMIN", "This email is already an admin");
            // making a job seeker or referrer an admin would take their account away: they use another email
            throw ApiException.conflict("EMAIL_HAS_ACCOUNT",
                    "This email already has a job seeker or referrer account. Invite a different email for the admin.");
        }
        if (invites.findByEmailIgnoreCaseAndAcceptedAtIsNull(email).isPresent()) {
            throw ApiException.conflict("INVITE_EXISTS", "This email is already invited");
        }
        AdminInvite i = new AdminInvite();
        i.setEmail(email);
        i.setInvitedBy(adminId);
        i.setCreatedAt(Instant.now(clock));
        invites.save(i);
        audit.log(adminId, "ADMIN_INVITED", "admin_invite", i.getId(), Map.of("email", email));
        return dto(i);
    }

    @Transactional
    public void remove(Long adminId, Long inviteId) {
        AdminInvite i = invites.findById(inviteId).filter(x -> x.getAcceptedAt() == null)
                .orElseThrow(() -> ApiException.notFound("Invite"));
        invites.delete(i);
        audit.log(adminId, "ADMIN_INVITE_REMOVED", "admin_invite", i.getId(), Map.of("email", i.getEmail()));
    }

    private InviteDto dto(AdminInvite i) {
        String by = users.findById(i.getInvitedBy()).map(User::getUsername).orElse(null);
        return new InviteDto(i.getId(), i.getEmail(), i.getInvitedBy(), by, i.getCreatedAt());
    }
}
