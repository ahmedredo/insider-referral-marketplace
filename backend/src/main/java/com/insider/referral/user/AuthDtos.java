package com.insider.referral.user;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

public final class AuthDtos {
    private AuthDtos() {}

    public record RegisterRequest(
            @NotBlank @Size(max = 30) String username,
            @NotBlank @Size(min = 8, max = 100) String password,
            @NotNull Role role,
            @NotBlank @Size(max = 255) String fullName,
            /** Optional: LinkedIn is its own step after sign-up (it may be given here to save a step). */
            String linkedinUrl,
            /** Also create the other role now: look for a job and refer, from one account. */
            Boolean bothRoles) {}

    /**
     * First call sends only idToken; a new user then sends it again with the sign-up fields.
     * {@code username} is optional (made from the Google email when missing). A referrer can also send where
     * they work ({@code companyId} picked from the search or a new {@code companyName}, {@code roleTitle},
     * {@code showRoleTitle}: the work check starts right away when LinkedIn is given too) and appear
     * {@code anonymous} under a {@code nickname} of their choice. A referrer always gets job search too.
     */
    public record GoogleAuthRequest(
            @NotBlank String idToken,
            Role role,
            @Size(max = 30) String username,
            @Size(max = 255) String fullName,
            String linkedinUrl,
            Boolean bothRoles,
            Boolean anonymous,
            @Size(max = 40) String nickname,
            Long companyId,
            @Size(max = 255) String companyName,
            @Size(max = 255) String roleTitle,
            Boolean showRoleTitle) {}

    public record GoogleConfigResponse(String clientId) {}

    /**
     * Sign in with Apple is offered when {@code enabled}. {@code simulated}: a test server without Apple keys
     * (the apps ask for an email instead of opening Apple's sheet).
     */
    public record AppleConfigResponse(boolean enabled, boolean simulated) {}

    /**
     * Delete the signed-in account. {@code appleAuthorizationCode}: for an account that signs in with Apple, a fresh
     * code from Apple's sheet, so the server can revoke the app's Apple tokens (optional; ignored otherwise).
     */
    public record DeleteAccountRequest(@Size(max = 2048) String appleAuthorizationCode) {}

    /** Link a Google account to the signed-in account (same email address). */
    public record LinkGoogleRequest(@NotBlank String idToken) {}

    /** Switch to a role; the profile for it is created on first use. */
    public record SwitchRoleRequest(@NotNull Role role) {}

    public record LoginRequest(@NotBlank String username, @NotBlank String password) {}

    /** The private admin page: its key (from the page address) and either a Google token or username + password. */
    public record AdminEntryRequest(@NotBlank String key) {}

    public record AdminGoogleRequest(@NotBlank String key, @NotBlank String idToken) {}

    public record AdminLoginRequest(@NotBlank String key, @NotBlank String username, @NotBlank String password) {}

    public record RefreshRequest(@NotBlank String refreshToken) {}

    public record TokenResponse(String accessToken, String refreshToken, long expiresIn, MeResponse user) {}

    /**
     * {@code role} is the role this session acts as; {@code roles} every role the user holds.
     * {@code username} is how admins sign in and how accounts are shown; {@code email} comes from Google.
     * {@code approvalStatus}: the admin review of the account; reason and note are shown when rejected.
     * The two sign-up steps, each with its own status: {@code emailVerified} (+ {@code googleLinked} / {@code appleLinked}) and
     * {@code linkedinStatus}. Neither waits for the other.
     */
    public record MeResponse(Long id, Role role, java.util.List<Role> roles, String username, String email,
                             String linkedinUrl, User.Approval approvalStatus, String approvalReason, String approvalNote,
                             boolean emailVerified, boolean hasPassword, boolean googleLinked,
                             User.LinkedinStatus linkedinStatus, boolean appleLinked) {
        public static MeResponse of(User u, Role role, java.util.List<Role> roles) {
            return new MeResponse(u.getId(), role, roles, u.getUsername(), u.getEmail(),
                    u.getLinkedinUrl(), u.getApprovalStatus(), u.getApprovalReason(), u.getApprovalNote(),
                    u.isEmailVerified(), u.getPasswordHash() != null, u.getGoogleSub() != null, u.getLinkedinStatus(),
                    u.getAppleSub() != null);
        }
    }

    public record ForgotPasswordRequest(@NotBlank @Size(max = 255) String email) {}

    public record ResetPasswordRequest(@NotBlank String token, @NotBlank @Size(min = 8, max = 100) String newPassword) {}

    public record VerifyEmailRequest(@NotBlank String token) {}

    /** currentPassword: not needed when the account has none yet (created with Google). */
    public record ChangePasswordRequest(String currentPassword, @NotBlank @Size(min = 8, max = 100) String newPassword) {}
}
