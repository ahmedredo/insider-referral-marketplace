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
    private final boolean secureCookie;
    private final java.time.Duration refreshTtl;

    public AuthController(AuthService auth,
                          @org.springframework.beans.factory.annotation.Value("${app.cookie.secure:false}") boolean secureCookie,
                          @org.springframework.beans.factory.annotation.Value("${app.jwt.refresh-ttl}") java.time.Duration refreshTtl) {
        this.auth = auth;
        this.secureCookie = secureCookie;
        this.refreshTtl = refreshTtl;
    }

    @PostMapping("/auth/register")
    @ResponseStatus(HttpStatus.CREATED)
    public TokenResponse register(@Valid @RequestBody RegisterRequest body, HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.register(body), req, res);
    }

    @PostMapping("/auth/login")
    public TokenResponse login(@Valid @RequestBody LoginRequest body, HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.login(body, req.getRemoteAddr()), req, res);
    }

    /** Sign in (or finish signing up) with a Google ID token. */
    @PostMapping("/auth/google")
    public TokenResponse google(@Valid @RequestBody GoogleAuthRequest body, HttpServletRequest req, HttpServletResponse res) {
        return deliver(auth.google(body, req.getRemoteAddr()), req, res);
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
