package com.insider.dev;

import com.insider.referral.common.ApiException;
import com.insider.referral.user.GoogleTokenVerifier;

/**
 * DEV SERVER ONLY (test classpath, never in the production jar): "Sign in with Google" without Google, for local
 * testing on the web and the emulator. Active when no GOOGLE_CLIENT_ID is set; the config endpoint then returns the
 * client id {@code "dev"}, and the apps ask for a Gmail address instead of opening Google.
 * The "ID token" is {@code dev:<email>|<full name>}.
 */
class DevGoogleVerifier implements GoogleTokenVerifier {
    static final String CLIENT_ID = "dev";

    @Override
    public boolean enabled() { return true; }

    @Override
    public String clientId() { return CLIENT_ID; }

    @Override
    public GoogleIdentity verify(String idToken) {
        if (idToken == null || !idToken.startsWith("dev:")) {
            throw ApiException.badRequest("GOOGLE_TOKEN_INVALID", "Dev sign-in expects dev:<email>|<name>");
        }
        String rest = idToken.substring(4);
        int bar = rest.indexOf('|');
        String email = (bar < 0 ? rest : rest.substring(0, bar)).trim().toLowerCase();
        String name = bar < 0 ? null : rest.substring(bar + 1).trim();
        if (!email.matches("[^@\\s]+@[^@\\s]+\\.[^@\\s]+")) {
            throw ApiException.badRequest("GOOGLE_TOKEN_INVALID", "Enter an email address");
        }
        return new GoogleIdentity("dev-" + email, email, name == null || name.isEmpty() ? null : name);
    }
}
