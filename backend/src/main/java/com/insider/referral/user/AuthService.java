package com.insider.referral.user;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.profile.CandidateProfile;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.profile.ProfileService;
import com.insider.referral.profile.ReferrerProfile;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.security.Hashing;
import com.insider.referral.security.JwtService;
import com.insider.referral.settings.SettingKey;
import com.insider.referral.settings.SettingsService;
import com.insider.referral.user.AuthDtos.*;
import com.insider.referral.verification.VerificationService;

@Service
public class AuthService {
    private final UserRepository users;
    private final BlacklistRepository blacklist;
    private final RefreshTokenRepository refreshTokens;
    private final CandidateProfileRepository candidates;
    private final ReferrerProfileRepository referrers;
    private final PasswordEncoder encoder;
    private final JwtService jwt;
    private final SettingsService settings;
    private final com.insider.referral.request.PointsService points;
    private final RateLimiter rateLimiter;
    private final GoogleTokenVerifier google;
    private final AppleTokenVerifier apple;
    private final ProfileService profiles;
    private final VerificationService verification;
    private final Clock clock;
    private final Duration refreshTtl;
    private final int registerPerIpPerHour;
    /** Password sign-ins from one address per 15 minutes. */
    private final int loginPerIp;
    private final com.insider.referral.notification.NotificationService notifications;
    private final AccountEmailService accountEmails;
    private final AdminAccessService adminAccess;
    /** Development / tests: new accounts are approved right away instead of waiting for an admin. */
    @Value("${app.accounts.auto-approve:false}")
    private boolean autoApprove;
    /**
     * The admin entrance key (ADMIN_ENTRY_KEY). When set, admins sign in only through the private admin page, whose
     * address holds this key; the public sign-in treats admin accounts like unknown ones. Blank: no separate door.
     */
    @Value("${app.admin.entry-key:}")
    private String adminEntryKey;

    public AuthService(UserRepository users, BlacklistRepository blacklist, RefreshTokenRepository refreshTokens,
                       CandidateProfileRepository candidates,
                       ReferrerProfileRepository referrers, PasswordEncoder encoder, JwtService jwt,
                       SettingsService settings, RateLimiter rateLimiter, GoogleTokenVerifier google, AppleTokenVerifier apple,
                       ProfileService profiles, VerificationService verification, Clock clock,
                       @Value("${app.jwt.refresh-ttl}") Duration refreshTtl,
                       @Value("${app.rate-limit.register-per-ip-per-hour:20}") int registerPerIpPerHour,
                       @Value("${app.rate-limit.login-per-ip:50}") int loginPerIp,
                       com.insider.referral.notification.NotificationService notifications,
                       AccountEmailService accountEmails, AdminAccessService adminAccess,
                       com.insider.referral.request.PointsService points) {
        this.points = points;
        this.adminAccess = adminAccess;
        this.notifications = notifications;
        this.accountEmails = accountEmails;
        this.users = users;
        this.blacklist = blacklist;
        this.refreshTokens = refreshTokens;
        this.candidates = candidates;
        this.referrers = referrers;
        this.encoder = encoder;
        this.jwt = jwt;
        this.settings = settings;
        this.rateLimiter = rateLimiter;
        this.google = google;
        this.apple = apple;
        this.profiles = profiles;
        this.verification = verification;
        this.clock = clock;
        this.refreshTtl = refreshTtl;
        this.registerPerIpPerHour = registerPerIpPerHour;
        this.loginPerIp = loginPerIp;
    }

    @Transactional
    public TokenResponse register(RegisterRequest r, String clientIp) {
        // stops scripted mass sign-ups
        rateLimiter.check("register-ip:" + clientIp, registerPerIpPerHour, Duration.ofHours(1));
        // username accounts have no email (nothing to confirm); people sign up with Google, this is for tools and tests
        User u = createUser(r.role(), r.username(), null, encoder.encode(r.password()), null, r.fullName(),
                r.linkedinUrl(), Boolean.TRUE.equals(r.bothRoles()));
        return issueTokens(u);
    }

    /**
     * Sign in with Google (how everyone signs in, admins too). A known Google account (or an
     * existing account with the same, Google-verified email, which gets linked) is signed in. A new one gets
     * GOOGLE_SIGNUP_REQUIRED until the client sends the token again with role and name; the username is made
     * from the Google email when not given. A referrer can send where they work and a nickname in the same call.
     * An admin email (ADMIN_EMAILS or an admin's invite) signs in as ADMIN; its first sign-in creates the admin.
     */
    @Transactional
    public TokenResponse google(GoogleAuthRequest r, String clientIp) {
        rateLimiter.check("google-ip:" + clientIp, 50, Duration.ofMinutes(15));
        GoogleTokenVerifier.GoogleIdentity g = google.verify(r.idToken());
        return socialSignIn(Provider.GOOGLE, g.subject(), g.email(), r, false);
    }

    /** Whether admins have their own entrance (ADMIN_ENTRY_KEY is set). */
    boolean adminDoorOn() { return !isBlank(adminEntryKey); }

    /**
     * Checks the key of the private admin page. Wrong keys look exactly like a page that doesn't exist (404), and
     * guessing is slowed down per address. Without a configured key there is no admin page at all.
     */
    public void checkAdminKey(String key, String clientIp) {
        rateLimiter.check("admin-door-ip:" + clientIp, 20, Duration.ofMinutes(15));
        boolean ok = adminDoorOn() && key != null && java.security.MessageDigest.isEqual(
                key.getBytes(java.nio.charset.StandardCharsets.UTF_8), adminEntryKey.getBytes(java.nio.charset.StandardCharsets.UTF_8));
        if (!ok) throw ApiException.notFound("Page");
    }

    /** Admin sign-in with Google, through the private admin page: only admin emails get in. */
    @Transactional
    public TokenResponse adminGoogle(String key, String idToken, String clientIp) {
        checkAdminKey(key, clientIp);
        rateLimiter.check("google-ip:" + clientIp, 50, Duration.ofMinutes(15));
        GoogleTokenVerifier.GoogleIdentity g = google.verify(idToken);
        return socialSignIn(Provider.GOOGLE, g.subject(), g.email(), new GoogleAuthRequest(idToken, null, null, null, null,
                null, null, null, null, null, null, null), true);
    }

    /** The emergency username + password admin, through the private admin page. */
    @Transactional
    public TokenResponse adminLogin(String key, LoginRequest r, String clientIp) {
        checkAdminKey(key, clientIp);
        return login(r, clientIp, true);
    }

    /** What the public sign-in says to an admin when admins have their own entrance: the same as for a stranger. */
    private static ApiException signInFailed() {
        return new ApiException(HttpStatus.UNAUTHORIZED, "BAD_CREDENTIALS", "We couldn't sign you in");
    }

    /**
     * Sign in with Apple: the same as Google (same body, same sign-up completion, APPLE_SIGNUP_REQUIRED for a new
     * account). Apple sends no name in the token, so the app passes the one Apple gave it as {@code fullName}.
     * An existing account with the same (Apple-verified) email gets Apple linked.
     */
    @Transactional
    public TokenResponse apple(GoogleAuthRequest r, String clientIp) {
        rateLimiter.check("apple-ip:" + clientIp, 50, Duration.ofMinutes(15));
        AppleTokenVerifier.AppleIdentity a = apple.verify(r.idToken());
        return socialSignIn(Provider.APPLE, a.subject(), a.email(), r, false);
    }

    public AppleConfigResponse appleConfig() {
        return new AppleConfigResponse(apple.enabled(), apple.simulated());
    }

    private enum Provider { GOOGLE, APPLE }

    /** {@code viaAdminDoor}: from the private admin page, where only admins get in. */
    private TokenResponse socialSignIn(Provider provider, String subject, String email, GoogleAuthRequest r, boolean viaAdminDoor) {
        boolean isApple = provider == Provider.APPLE;
        var existing = (isApple ? users.findByAppleSub(subject) : users.findByGoogleSub(subject))
                .or(() -> users.findByEmailIgnoreCase(Normalizers.email(email)));
        boolean adminEmail = adminAccess.isAdminEmail(email);
        boolean adminAccount = existing.map(u -> u.getRole() == Role.ADMIN).orElse(adminEmail);
        // with a separate admin entrance, admins never sign in from the public page, and nobody else from theirs
        if (viaAdminDoor && !adminAccount) throw signInFailed();
        if (!viaAdminDoor && adminAccount && adminDoorOn() && !isApple) throw signInFailed();
        if (existing.isPresent()) {
            User u = existing.get();
            requireActive(u);
            boolean admin = u.getRole() == Role.ADMIN;
            if (admin && isApple) throw adminUsesGoogle();
            // never a silent promotion: the job seeker / referrer account stays as it is
            if (adminEmail && !admin) {
                throw ApiException.conflict("ADMIN_EMAIL_HAS_ACCOUNT",
                        "This email already has a job seeker or referrer account, so it can't become an admin. Use another Google account for admin work.");
            }
            if (isApple && u.getAppleSub() == null) u.setAppleSub(subject);
            if (!isApple && u.getGoogleSub() == null) u.setGoogleSub(subject);
            u.setEmailVerified(true);                 // Google / Apple confirmed this address
            return issueTokens(u);
        }
        if (adminEmail) {
            if (isApple) throw adminUsesGoogle();
            return issueTokens(createAdmin(email, subject));
        }
        if (r.role() == null || isBlank(r.fullName())) {
            throw new ApiException(HttpStatus.NOT_FOUND, provider + "_SIGNUP_REQUIRED", "Finish creating your account");
        }
        String username = isBlank(r.username()) ? usernameFromEmail(email) : r.username();
        User u = createUser(r.role(), username, email, null, isApple ? null : subject, r.fullName(), r.linkedinUrl(),
                Boolean.TRUE.equals(r.bothRoles()));
        if (isApple) {
            u.setAppleSub(subject);
            u.setEmailVerified(true);                 // Apple already confirmed the address
        }
        if (r.role() == Role.REFERRER) {
            // all in this one transaction: a taken nickname or a bad company leaves no half-made account
            if (Boolean.TRUE.equals(r.anonymous())) profiles.startAnonymous(u.getId(), r.nickname());
            // the work check needs LinkedIn: without it the referrer adds both on the next page
            boolean company = r.companyId() != null || !isBlank(r.companyName());
            if (company && !isBlank(r.roleTitle()) && u.getLinkedinUrl() != null) {
                verification.start(u.getId(), new VerificationService.StartVerification(
                        r.companyId(), r.companyName(), r.roleTitle(), r.showRoleTitle(), null));
            }
        }
        return issueTokens(u);
    }

    private static ApiException adminUsesGoogle() {
        return new ApiException(HttpStatus.FORBIDDEN, "ADMIN_USE_GOOGLE", "Admins sign in with Google");
    }

    /** The first Google sign-in of an admin email: an approved ADMIN, no profile, no onboarding, no role choice. */
    private User createAdmin(String rawEmail, String googleSub) {
        String email = Normalizers.email(rawEmail);
        if (blacklist.existsByEmailIgnoreCase(email)) {
            throw new ApiException(HttpStatus.FORBIDDEN, "BLACKLISTED", "This email or LinkedIn profile is not allowed on the platform");
        }
        User u = new User();
        u.setRole(Role.ADMIN);
        u.setUsername(usernameFromEmail(email));
        u.setEmail(email);
        u.setGoogleSub(googleSub);
        u.setEmailVerified(true);
        u.setApprovalStatus(User.Approval.APPROVED);
        u.setCreatedAt(Instant.now(clock));
        users.save(u);
        adminAccess.accepted(email, u.getId());
        return u;
    }

    /** A free username made from the Google email: "sara.ali@gmail.com" -> "sara.ali", then "sara.ali2"... */
    private String usernameFromEmail(String email) {
        String local = email == null ? "" : email.substring(0, Math.max(0, email.indexOf('@') < 0 ? email.length() : email.indexOf('@')));
        String base = local.toLowerCase(java.util.Locale.ROOT).replaceAll("[^a-z0-9._]", "").replaceAll("^[.]+|[.]+$", "");
        if (base.length() > 26) base = base.substring(0, 26).replaceAll("[.]+$", "");
        if (base.length() < 3) base = (base + "user").substring(0, Math.max(3, base.length() + 4));
        String candidate = base;
        for (int n = 2; users.existsByUsername(candidate); n++) candidate = base + n;
        return candidate;
    }

    /**
     * Link Google to the signed-in account: the Google address must be the account's address (that is the
     * email step: Google confirms it). Nothing about LinkedIn changes.
     */
    @Transactional
    public MeResponse linkGoogle(Long userId, Role activeRole, String idToken) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        GoogleTokenVerifier.GoogleIdentity g = google.verify(idToken);
        if (!Normalizers.email(g.email()).equalsIgnoreCase(u.getEmail())) {
            throw ApiException.conflict("GOOGLE_EMAIL_MISMATCH", "Use the Google account of " + u.getEmail());
        }
        users.findByGoogleSub(g.subject()).filter(o -> !o.getId().equals(userId)).ifPresent(o -> {
            throw ApiException.conflict("GOOGLE_TAKEN", "This Google account is linked to another account");
        });
        u.setGoogleSub(g.subject());
        u.setEmailVerified(true);
        return MeResponse.of(u, activeRole, rolesOf(u));
    }

    public GoogleConfigResponse googleConfig() {
        return new GoogleConfigResponse(google.clientId());
    }

    /** {@code rawEmail} only for Google accounts (the Google-verified address); null for username sign-ups. */
    private User createUser(Role role, String rawUsername, String rawEmail, String passwordHash, String googleSub, String fullName,
                            String rawLinkedin, boolean bothRoles) {
        if (role == Role.ADMIN) throw ApiException.forbidden("Admins cannot self-register");
        String username = Normalizers.validUsername(rawUsername);
        String email = Normalizers.email(rawEmail);
        // LinkedIn is its own step after sign-up; when given here it is only saved (not yet verified)
        String linkedin = isBlank(rawLinkedin) ? null : Normalizers.linkedin(rawLinkedin);

        // Blocks stick: a blocked user's email + LinkedIn can't come back (spec 7).
        if ((email != null && blacklist.existsByEmailIgnoreCase(email)) || (linkedin != null && blacklist.existsByLinkedinUrl(linkedin))) {
            throw new ApiException(HttpStatus.FORBIDDEN, "BLACKLISTED", "This email or LinkedIn profile is not allowed on the platform");
        }
        if (users.existsByUsername(username)) throw ApiException.conflict("USERNAME_TAKEN", "Username already taken");
        if (email != null && users.existsByEmailIgnoreCase(email)) throw ApiException.conflict("EMAIL_TAKEN", "Email already registered");
        if (linkedin != null && users.existsByLinkedinUrl(linkedin)) throw ApiException.conflict("LINKEDIN_TAKEN", "LinkedIn profile already registered");

        Instant now = Instant.now(clock);
        User u = new User();
        u.setRole(role);
        u.setUsername(username);
        u.setEmail(email);
        u.setPasswordHash(passwordHash);
        u.setGoogleSub(googleSub);
        u.setLinkedinUrl(linkedin);
        u.setLinkedinStatus(linkedin == null ? User.LinkedinStatus.NOT_ADDED : User.LinkedinStatus.UNVERIFIED);
        u.setEmailVerified(googleSub != null);    // Google already confirmed the address
        u.setCreatedAt(now);
        u.setApprovalStatus(autoApprove ? User.Approval.APPROVED : User.Approval.PENDING);
        users.save(u);

        createProfile(u.getId(), role, fullName, now);
        if (role == Role.REFERRER) bothRoles = true; // referrers can always look for a job too
        if (bothRoles) createProfile(u.getId(), role == Role.CANDIDATE ? Role.REFERRER : Role.CANDIDATE, fullName, now);
        if (!autoApprove) adminReview(fullName.trim(), false);
        return u;
    }

    private void createProfile(Long userId, Role role, String fullName, Instant now) {
        if (role == Role.CANDIDATE) {
            CandidateProfile p = new CandidateProfile();
            p.setUserId(userId);
            p.setFullName(fullName.trim());
            p.setPointsBalance(points.dailyAllowance());
            p.setPointsResetAt(now);
            // one real photo per person: a side added later starts with the photo the other side already has
            referrers.findById(userId).ifPresent(r -> p.setPhotoFileId(r.getPhotoFileId()));
            candidates.save(p);
        } else {
            ReferrerProfile p = new ReferrerProfile();
            p.setUserId(userId);
            p.setFullName(fullName.trim());
            candidates.findById(userId).ifPresent(c -> p.setPhotoFileId(c.getPhotoFileId()));
            referrers.save(p);
        }
    }

    private static boolean isBlank(String s) { return s == null || s.isBlank(); }

    @Transactional
    public TokenResponse login(LoginRequest r, String clientIp) {
        return login(r, clientIp, false);
    }

    private TokenResponse login(LoginRequest r, String clientIp, boolean viaAdminDoor) {
        String username = Normalizers.username(r.username());
        rateLimiter.check("login:" + username, 10, Duration.ofMinutes(15));
        rateLimiter.check("login-ip:" + clientIp, loginPerIp, Duration.ofMinutes(15));
        User u = users.findByUsername(username)
                .filter(x -> x.getPasswordHash() != null && encoder.matches(r.password(), x.getPasswordHash()))
                .orElseThrow(() -> new ApiException(HttpStatus.UNAUTHORIZED, "BAD_CREDENTIALS", "Wrong username or password"));
        boolean admin = u.getRole() == Role.ADMIN;
        if (viaAdminDoor != admin && (viaAdminDoor || adminDoorOn())) {
            throw new ApiException(HttpStatus.UNAUTHORIZED, "BAD_CREDENTIALS", "Wrong username or password");
        }
        requireActive(u);
        return issueTokens(u);
    }

    /** How long a just-rotated refresh token still works (parallel refreshes from one browser). */
    static final Duration REUSE_GRACE = Duration.ofSeconds(30);

    /** Refresh tokens rotate: the old one is revoked on every use. */
    // noRollbackFor: revoking every session on reuse must stick even though the call then fails with 401
    @Transactional(noRollbackFor = ApiException.class)
    public TokenResponse refresh(String refreshToken) {
        RefreshToken t = refreshTokens.findByTokenHash(Hashing.sha256(refreshToken))
                .orElseThrow(() -> new ApiException(HttpStatus.UNAUTHORIZED, "INVALID_REFRESH_TOKEN", "Invalid refresh token"));
        Instant now = Instant.now(clock);
        if (t.isRevoked()) {
            // The same browser often refreshes twice at once (several tabs, parallel calls after a reload): a token
            // rotated a moment ago still works. Later reuse means it was copied: end every session of that user.
            boolean justRotated = t.getRotatedAt() != null && t.getRotatedAt().plus(REUSE_GRACE).isAfter(now);
            if (!justRotated) {
                refreshTokens.revokeAllForUser(t.getUserId());
                throw new ApiException(HttpStatus.UNAUTHORIZED, "INVALID_REFRESH_TOKEN", "Invalid refresh token");
            }
        }
        if (t.getExpiresAt().isBefore(now)) {
            throw new ApiException(HttpStatus.UNAUTHORIZED, "INVALID_REFRESH_TOKEN", "Refresh token expired");
        }
        if (!t.isRevoked()) {
            t.setRevoked(true);
            t.setRotatedAt(now);
        }
        User u = users.findById(t.getUserId()).orElseThrow(() -> ApiException.notFound("User"));
        requireActive(u);
        // keep acting as the same role the session had
        Role role = t.getRole() != null && rolesOf(u).contains(t.getRole()) ? t.getRole() : u.getRole();
        return issueTokens(u, role);
    }

    @Transactional
    public void logout(Long userId) {
        refreshTokens.revokeAllForUser(userId);
    }

    @Transactional
    public void logoutByRefreshToken(String refreshToken) {
        refreshTokens.findByTokenHash(Hashing.sha256(refreshToken)).ifPresent(t -> refreshTokens.revokeAllForUser(t.getUserId()));
    }

    /** After fixing a rejected profile: back in the admin's queue. */
    @Transactional
    public MeResponse requestReview(Long userId, Role activeRole) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        if (u.getApprovalStatus() != User.Approval.REJECTED) {
            throw ApiException.conflict("NOT_REJECTED", "Your account is not rejected");
        }
        u.setApprovalStatus(User.Approval.PENDING);
        String name = candidates.findById(userId).map(c -> c.getFullName())
                .or(() -> referrers.findById(userId).map(r -> r.getFullName())).orElse(u.getUsername());
        adminReview(name, true);
        return MeResponse.of(u, activeRole, rolesOf(u));
    }

    private void adminReview(String name, boolean again) {
        notifications.notifyAdmins(com.insider.referral.notification.NotificationType.ADMIN_ACCOUNT_TO_REVIEW,
                java.util.Map.of("name", name, "again", again, "link", "/admin/users"));
    }

    public MeResponse me(Long userId, Role activeRole) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        return MeResponse.of(u, activeRole, rolesOf(u));
    }

    /**
     * Act as the other role. A candidate can start referring (and a referrer start looking for a job) at any
     * time: the first switch creates that profile from the existing name. Referrers still need verification.
     */
    @Transactional
    public TokenResponse switchRole(Long userId, Role role) {
        User u = users.findById(userId).orElseThrow(() -> ApiException.notFound("User"));
        requireActive(u);
        if (role == Role.ADMIN || u.getRole() == Role.ADMIN) throw ApiException.forbidden("Admins can't switch roles");
        if (!rolesOf(u).contains(role)) {
            String name = candidates.findById(userId).map(CandidateProfile::getFullName)
                    .or(() -> referrers.findById(userId).map(ReferrerProfile::getFullName)).orElse("");
            createProfile(userId, role, name, Instant.now(clock));
        }
        u.setRole(role);
        return issueTokens(u, role);
    }

    /** Every role the user holds: ADMIN, or CANDIDATE and/or REFERRER by the profiles they have. */
    public List<Role> rolesOf(User u) {
        if (u.getRole() == Role.ADMIN) return List.of(Role.ADMIN);
        List<Role> out = new ArrayList<>(2);
        if (candidates.existsById(u.getId())) out.add(Role.CANDIDATE);
        if (referrers.existsById(u.getId())) out.add(Role.REFERRER);
        return out;
    }

    private void requireActive(User u) {
        if (u.getStatus() == User.Status.BLOCKED) {
            throw new ApiException(HttpStatus.FORBIDDEN, "ACCOUNT_BLOCKED", "This account has been blocked");
        }
        if (u.getStatus() == User.Status.DELETED) {
            throw new ApiException(HttpStatus.UNAUTHORIZED, "ACCOUNT_DELETED", "This account was deleted");
        }
    }

    /** Sign-in continues in the role the user used last. */
    private TokenResponse issueTokens(User u) {
        return issueTokens(u, u.getRole());
    }

    private TokenResponse issueTokens(User u, Role role) {
        String raw = Hashing.randomToken();
        Instant now = Instant.now(clock);
        RefreshToken t = new RefreshToken();
        t.setUserId(u.getId());
        t.setTokenHash(Hashing.sha256(raw));
        t.setCreatedAt(now);
        t.setExpiresAt(now.plus(refreshTtl));
        t.setRole(role);
        refreshTokens.save(t);
        return new TokenResponse(jwt.issueAccessToken(u.getId(), role, rolesOf(u)), raw, jwt.accessTtlSeconds(), MeResponse.of(u, role, rolesOf(u)));
    }
}
