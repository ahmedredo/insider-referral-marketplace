package com.insider.referral.user;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

public final class AuthDtos {
    private AuthDtos() {}

    public record RegisterRequest(
            @NotBlank @Email String email,
            @NotBlank @Size(min = 8, max = 100) String password,
            @NotNull Role role,
            @NotBlank @Size(max = 255) String fullName,
            /** Optional: LinkedIn is its own step after sign-up (it may be given here to save a step). */
            String linkedinUrl,
            /** Also create the other role now: look for a job and refer, from one account. */
            Boolean bothRoles) {}

    /** First call sends only idToken; a new user then sends it again with the sign-up fields. */
    public record GoogleAuthRequest(
            @NotBlank String idToken,
            Role role,
            @Size(max = 255) String fullName,
            String linkedinUrl,
            Boolean bothRoles) {}

    public record GoogleConfigResponse(String clientId) {}

    /** Link a Google account to the signed-in account (same email address). */
    public record LinkGoogleRequest(@NotBlank String idToken) {}

    /** Switch to a role; the profile for it is created on first use. */
    public record SwitchRoleRequest(@NotNull Role role) {}

    public record LoginRequest(@NotBlank String email, @NotBlank String password) {}

    public record RefreshRequest(@NotBlank String refreshToken) {}

    public record TokenResponse(String accessToken, String refreshToken, long expiresIn, MeResponse user) {}

    /** {@code role} is the role this session acts as; {@code roles} every role the user holds. */
    /** {@code approvalStatus}: the admin review of the account; reason and note are shown when rejected. */
    /**
     * The two sign-up steps, each with its own status: {@code emailVerified} (+ {@code googleLinked}) and
     * {@code linkedinStatus}. Neither waits for the other.
     */
    public record MeResponse(Long id, Role role, java.util.List<Role> roles, String email,
                             String linkedinUrl, User.Approval approvalStatus, String approvalReason, String approvalNote,
                             boolean emailVerified, boolean hasPassword, boolean googleLinked,
                             User.LinkedinStatus linkedinStatus) {
        public static MeResponse of(User u, Role role, java.util.List<Role> roles) {
            return new MeResponse(u.getId(), role, roles, u.getEmail(),
                    u.getLinkedinUrl(), u.getApprovalStatus(), u.getApprovalReason(), u.getApprovalNote(),
                    u.isEmailVerified(), u.getPasswordHash() != null, u.getGoogleSub() != null, u.getLinkedinStatus());
        }
    }

    public record ForgotPasswordRequest(@NotBlank @Size(max = 255) String email) {}

    public record ResetPasswordRequest(@NotBlank String token, @NotBlank @Size(min = 8, max = 100) String newPassword) {}

    public record VerifyEmailRequest(@NotBlank String token) {}

    /** currentPassword: not needed when the account has none yet (created with Google). */
    public record ChangePasswordRequest(String currentPassword, @NotBlank @Size(min = 8, max = 100) String newPassword) {}
}
