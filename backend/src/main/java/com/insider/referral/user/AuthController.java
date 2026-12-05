package com.insider.referral.user;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.user.AuthDtos.*;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.validation.Valid;

@RestController
@RequestMapping("/api/v1")
public class AuthController {
    /**
     * Browsers get the refresh token only as an HttpOnly cookie scoped to /api/v1/auth (unreadable by
     * JavaScript, so an XSS bug can't steal a 30-day session). Mobile apps send "X-Client: mobile" and
     * receive it in the body to keep in the OS secure storage.
     */
    static final String COOKIE = "ir_refresh";
    private static final String COOKIE_PATH = "/api/v1/auth";

    private final AuthService auth;
    private final AccountEmailService accountEmails;
    private final AccountDeletionService accountDeletion;
    private final boolean secureCookie;
    private final java.time.Duration refreshTtl;

    public AuthController(AuthService auth, AccountEmailService accountEmails, AccountDeletionService accountDeletion,
                          @org.springframework.beans.factory.annotation.Value("${app.cookie.secure:false}") boolean secureCookie,
                          @org.springframework.beans.factory.annotation.Value("${app.jwt.refresh-ttl}") java.time.Duration refreshTtl) {
        this.auth = auth;
        this.accountEmails = accountEmails;
        this.accountDeletion = accountDeletion;
        this.secureCookie = secureCookie;
        this.refreshTtl = refreshTtl;
    }

    @PostMapping("/auth/register")
    @ResponseStatus(HttpStatus.CREATED)
    public TokenResponse register(@Valid @RequestBody RegisterRequest body, HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.register(body, req.getRemoteAddr()), req, res);
    }

    @PostMapping("/auth/login")
    public TokenResponse login(@Valid @RequestBody LoginRequest body, HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.login(body, req.getRemoteAddr()), req, res);
    }

    /**
     * The private admin page asks whether its key is right before showing anything (a wrong key is a 404, like a
     * page that doesn't exist). Then admins sign in there with Google, or the emergency username + password.
     */
    @PostMapping("/auth/admin/entry")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void adminEntry(@Valid @RequestBody AdminEntryRequest body, HttpServletRequest req) {
        auth.checkAdminKey(body.key(), req.getRemoteAddr());
    }

    @PostMapping("/auth/admin/google")
    public TokenResponse adminGoogle(@Valid @RequestBody AdminGoogleRequest body, HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.adminGoogle(body.key(), body.idToken(), req.getRemoteAddr()), req, res);
    }

    @PostMapping("/auth/admin/login")
    public TokenResponse adminLogin(@Valid @RequestBody AdminLoginRequest body, HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.adminLogin(body.key(), new LoginRequest(body.username(), body.password()), req.getRemoteAddr()), req, res);
    }

    /** Sign in (or finish signing up) with a Google ID token. */
    @PostMapping("/auth/google")
    public TokenResponse google(@Valid @RequestBody GoogleAuthRequest body, HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.google(body, req.getRemoteAddr()), req, res);
    }

    /** Link a Google account (same address) to the signed-in account: confirms the email. */
    @PostMapping("/me/google")
    public MeResponse linkGoogle(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody LinkGoogleRequest body) {
        return auth.linkGoogle(me.id(), me.role(), body.idToken());
    }

    /** Sign in (or finish signing up) with an Apple identity token: the same body and flow as Google. */
    @PostMapping("/auth/apple")
    public TokenResponse apple(@Valid @RequestBody GoogleAuthRequest body, HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.apple(body, req.getRemoteAddr()), req, res);
    }

    /** Whether the "Sign in with Apple" button is shown. */
    @GetMapping("/auth/apple/config")
    public AppleConfigResponse appleConfig() {
        return auth.appleConfig();
    }

    /**
     * Delete the signed-in account (and sign out everywhere). 409 ACTIVE_REFERRALS while a referral is under way.
     */
    @DeleteMapping("/me")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deleteAccount(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody(required = false) DeleteAccountRequest body,
                              HttpServletResponse res) {
        accountDeletion.delete(me.id(), body == null ? null : body.appleAuthorizationCode());
        res.addHeader("Set-Cookie", cookie("", java.time.Duration.ZERO));
    }

    /** The public OAuth client id for the Google button, or null when Google sign-in is off. */
    @GetMapping("/auth/google/config")
    public GoogleConfigResponse googleConfig() {
        return auth.googleConfig();
    }

    /** Body token (mobile) or cookie (web). */
    @PostMapping("/auth/refresh")
    public TokenResponse refresh(@RequestBody(required = false) RefreshRequest body,
                                 @CookieValue(name = COOKIE, required = false) String cookie,
                                 HttpServletRequest req, HttpServletResponse res) {
        String token = body != null && body.refreshToken() != null && !body.refreshToken().isBlank() ? body.refreshToken() : cookie;
        if (token == null || token.isBlank()) {
            throw new com.insider.referral.common.ApiException(HttpStatus.UNAUTHORIZED, "INVALID_REFRESH_TOKEN", "Not signed in");
        }
        return deliver(auth.refresh(token), req, res);
    }

    /** Works with an access token, the refresh cookie, or both; always clears the cookie. */
    @PostMapping("/auth/logout")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void logout(@AuthenticationPrincipal AuthPrincipal me,
                       @CookieValue(name = COOKIE, required = false) String cookie, HttpServletResponse res) {
        if (me != null) auth.logout(me.id());
        else if (cookie != null) auth.logoutByRefreshToken(cookie);
        res.addHeader("Set-Cookie", cookie("", java.time.Duration.ZERO));
    }

    private TokenResponse deliver(TokenResponse t, HttpServletRequest req, HttpServletResponse res) {
        res.addHeader("Set-Cookie", cookie(t.refreshToken(), refreshTtl));
        boolean mobile = "mobile".equalsIgnoreCase(req.getHeader("X-Client"));
        return mobile ? t : new TokenResponse(t.accessToken(), null, t.expiresIn(), t.user());
    }

    private String cookie(String value, java.time.Duration maxAge) {
        return org.springframework.http.ResponseCookie.from(COOKIE, value)
                .httpOnly(true).secure(secureCookie).sameSite("Strict").path(COOKIE_PATH).maxAge(maxAge)
                .build().toString();
    }

    @GetMapping("/me")
    public MeResponse me(@AuthenticationPrincipal AuthPrincipal me) {
        return auth.me(me.id(), me.role());
    }

    // ---- password reset and email confirmation (links sent by email)

    /** Always 204, whether or not the email has an account. */
    @PostMapping("/auth/password/forgot")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void forgotPassword(@Valid @RequestBody ForgotPasswordRequest body, HttpServletRequest req) {
        accountEmails.forgotPassword(body.email(), req.getRemoteAddr());
    }

    @PostMapping("/auth/password/reset")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void resetPassword(@Valid @RequestBody ResetPasswordRequest body) {
        accountEmails.resetPassword(body.token(), body.newPassword());
    }

    /** No sign-in needed: the link may open in another browser or on the phone. */
    @PostMapping("/auth/email/verify")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void verifyEmail(@Valid @RequestBody VerifyEmailRequest body) {
        accountEmails.verify(body.token());
    }

    @PostMapping("/me/email/verification")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void resendVerification(@AuthenticationPrincipal AuthPrincipal me) {
        accountEmails.resendVerification(me.id());
    }

    @PostMapping("/me/password")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void changePassword(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody ChangePasswordRequest body) {
        accountEmails.changePassword(me.id(), body.currentPassword(), body.newPassword());
    }

    /** "I fixed my profile, please review my account again." */
    @PostMapping("/me/review-again")
    public MeResponse reviewAgain(@AuthenticationPrincipal AuthPrincipal me) {
        return auth.requestReview(me.id(), me.role());
    }

    /** Act as CANDIDATE or REFERRER; adds the role on first use. Returns fresh tokens for that role. */
    @PostMapping("/auth/switch-role")
    public TokenResponse switchRole(@AuthenticationPrincipal AuthPrincipal me, @Valid @RequestBody SwitchRoleRequest body,
                                    HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.switchRole(me.id(), body.role()), req, res);
    }
}
