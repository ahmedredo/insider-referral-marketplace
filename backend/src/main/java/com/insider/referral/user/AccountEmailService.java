package com.insider.referral.user;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.mail.Mailer;
import com.insider.referral.security.Hashing;

/**
 * Email confirmation and password reset by one-time links.
 * <ul>
 *   <li>Links carry a random token; only its SHA-256 is stored, it works once and expires
 *       (confirm: 2 days, reset: 1 hour). A new link replaces the older ones.</li>
 *   <li>"Forgot password" answers the same whether or not the email exists, so it can't be used to find accounts.</li>
 *   <li>A reset ends every session and confirms the email (the person just used the inbox).</li>
 * </ul>
 */
@Service
public class AccountEmailService {
    static final Duration VERIFY_TTL = Duration.ofDays(2);
    static final Duration RESET_TTL = Duration.ofHours(1);

    private final UserRepository users;
    private final AccountTokenRepository tokens;
    private final RefreshTokenRepository refreshTokens;
    private final PasswordEncoder encoder;
    private final RateLimiter rateLimiter;
    private final Mailer mailer;
    private final Clock clock;
    private final String webBaseUrl;

    public AccountEmailService(UserRepository users, AccountTokenRepository tokens, RefreshTokenRepository refreshTokens,
                               PasswordEncoder encoder, RateLimiter rateLimiter, Mailer mailer, Clock clock,
                               @Value("${app.web.base-url:http://localhost:4200}") String webBaseUrl) {
        this.users = users;
        this.tokens = tokens;
        this.refreshTokens = refreshTokens;
        this.encoder = encoder;
        this.rateLimiter = rateLimiter;
        this.mailer = mailer;
        this.clock = clock;
        this.webBaseUrl = webBaseUrl.replaceAll("/+$", "");
    }

    // ------------------------------------------------------------------ confirm the email address

    /** Sends (or re-sends) the confirmation link. */
    @Transactional
    public void sendVerification(User u) {
        if (u.isEmailVerified() || u.getEmail() == null) return;   // username accounts have no email
        String token = issue(u.getId(), AccountToken.Purpose.VERIFY_EMAIL, VERIFY_TTL);
        String url = webBaseUrl + "/verify-email?token=" + token;
        mail(u.getEmail(), "Confirm your email",
                "Confirm this is your email address so we can send you updates about your referrals. The link works for 2 days.",
                "Confirm email", url);
    }

    /** "Send the link again", from the banner. */
    @Transactional
    public void resendVerification(Long userId) {
        rateLimiter.check("verify-email:" + userId, 3, Duration.ofHours(1));
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        if (u.isEmailVerified()) throw ApiException.conflict("EMAIL_ALREADY_VERIFIED", "Your email is already confirmed");
        if (u.getEmail() == null) throw ApiException.badRequest("NO_EMAIL", "This account has no email address");
        sendVerification(u);
    }

    @Transactional
    public void verify(String token) {
        AccountToken t = use(token, AccountToken.Purpose.VERIFY_EMAIL);
        users.findById(t.getUserId()).ifPresent(u -> u.setEmailVerified(true));
    }

    // ------------------------------------------------------------------ password

    /** Always succeeds from the caller's view; sends a link only to an active account with that email. */
    @Transactional
    public void forgotPassword(String rawEmail, String clientIp) {
        String email = Normalizers.email(rawEmail);
        rateLimiter.check("pw-forgot-ip:" + clientIp, 20, Duration.ofHours(1));
        rateLimiter.check("pw-forgot:" + email, 3, Duration.ofHours(1));
        // only admins have passwords (everyone else signs in with Google)
        users.findByEmailIgnoreCase(email).filter(u -> u.getStatus() == User.Status.ACTIVE && u.getRole() == Role.ADMIN).ifPresent(u -> {
            String token = issue(u.getId(), AccountToken.Purpose.RESET_PASSWORD, RESET_TTL);
            mail(u.getEmail(), "Reset your password",
                    "Someone asked to reset the password of your Insider Referral account. If it was you, choose a new "
                            + "password with the button below; the link works for 1 hour. If it wasn't you, ignore this email.",
                    "Choose a new password", webBaseUrl + "/reset-password?token=" + token);
        });
    }

    @Transactional
    public void resetPassword(String token, String newPassword) {
        AccountToken t = use(token, AccountToken.Purpose.RESET_PASSWORD);
        User u = users.findById(t.getUserId()).orElseThrow(() -> ApiException.notFound("User"));
        if (u.getStatus() != User.Status.ACTIVE || u.getRole() != Role.ADMIN) {
            throw ApiException.badRequest("INVALID_TOKEN", "This link is no longer valid");
        }
        u.setPasswordHash(encoder.encode(newPassword));
        u.setEmailVerified(true);
        refreshTokens.revokeAllForUser(u.getId());        // signed out everywhere: someone else may have had the old one
        passwordChangedEmail(u);
    }

    /**
     * Admins only (from the account menu): job seekers and referrers sign in with Google and have no password.
     * An admin made from Google has none yet and can set one without it.
     */
    @Transactional
    public void changePassword(Long userId, String currentPassword, String newPassword) {
        rateLimiter.check("pw-change:" + userId, 10, Duration.ofHours(1));
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        if (u.getRole() != Role.ADMIN) {
            throw new ApiException(HttpStatus.FORBIDDEN, "PASSWORD_ADMIN_ONLY", "You sign in with Google, so there is no password to set");
        }
        if (u.getPasswordHash() != null
                && (currentPassword == null || !encoder.matches(currentPassword, u.getPasswordHash()))) {
            throw ApiException.badRequest("WRONG_PASSWORD", "Your current password is not right");
        }
        u.setPasswordHash(encoder.encode(newPassword));
        passwordChangedEmail(u);
    }

    // ------------------------------------------------------------------ helpers

    private String issue(Long userId, AccountToken.Purpose purpose, Duration ttl) {
        Instant now = Instant.now(clock);
        tokens.invalidate(userId, purpose, now);
        String raw = Hashing.randomToken();
        AccountToken t = new AccountToken();
        t.setUserId(userId);
        t.setPurpose(purpose);
        t.setTokenHash(Hashing.sha256(raw));
        t.setCreatedAt(now);
        t.setExpiresAt(now.plus(ttl));
        tokens.save(t);
        return raw;
    }

    private AccountToken use(String raw, AccountToken.Purpose purpose) {
        Instant now = Instant.now(clock);
        AccountToken t = raw == null || raw.isBlank() ? null
                : tokens.findByTokenHashAndPurpose(Hashing.sha256(raw.trim()), purpose).orElse(null);
        if (t == null || t.getUsedAt() != null || t.getExpiresAt().isBefore(now)) {
            throw ApiException.badRequest("INVALID_TOKEN", "This link has expired or was already used. Ask for a new one.");
        }
        t.setUsedAt(now);
        return t;
    }

    private void passwordChangedEmail(User u) {
        mail(u.getEmail(), "Your password was changed",
                "The password of your Insider Referral account was just changed. If it wasn't you, reset it now and contact us.",
                "Reset password", webBaseUrl + "/forgot-password");
    }

    /** After the transaction commits: no email for a change that was rolled back, and a slow mail server doesn't hold the DB. */
    private void mail(String to, String subject, String body, String button, String url) {
        if (to == null) return;                                     // username accounts have no email
        Runnable send = () -> mailer.send(to, subject, body + "\n\n" + url, Mailer.html(subject, body, button, url));
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override public void afterCommit() { send.run(); }
            });
        } else {
            send.run();
        }
    }

    /** Old links, every night with the sessions. */
    @Transactional
    public int purge() {
        return tokens.purge(Instant.now(clock).minus(Duration.ofDays(1)));
    }
}
