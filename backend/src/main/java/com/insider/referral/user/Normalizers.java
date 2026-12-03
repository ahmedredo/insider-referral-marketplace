package com.insider.referral.user;

import java.util.Locale;

import com.insider.referral.common.ApiException;

/** Canonical forms so uniqueness + blacklist checks can't be dodged with formatting tricks. */
public final class Normalizers {
    private Normalizers() {}

    /** "https://www.LinkedIn.com/in/John-Doe/?x=1" -> "linkedin.com/in/john-doe" */
    public static String linkedin(String url) {
        if (url == null || url.isBlank()) return null;
        String s = url.trim().toLowerCase(Locale.ROOT);
        s = s.replaceFirst("^https?://", "").replaceFirst("^(www\\.|[a-z]{2}\\.)", "");
        int q = s.indexOf('?');
        if (q >= 0) s = s.substring(0, q);
        int h = s.indexOf('#');
        if (h >= 0) s = s.substring(0, h);
        while (s.endsWith("/")) s = s.substring(0, s.length() - 1);
        if (!s.matches("linkedin\\.com/(in|company)/[^/\\s]+")) {
            throw ApiException.badRequest("INVALID_LINKEDIN_URL", "LinkedIn URL must look like linkedin.com/in/<name>");
        }
        return s;
    }

    public static String email(String email) {
        return email == null ? null : email.trim().toLowerCase(Locale.ROOT);
    }

    /** Usernames are case-insensitive: stored and compared in lowercase. */
    public static String username(String username) {
        return username == null ? null : username.trim().toLowerCase(Locale.ROOT);
    }

    /** 3-30 of a-z, 0-9, "." and "_", not starting or ending with "." (checked on the lowercase form). */
    public static String validUsername(String raw) {
        String u = username(raw);
        if (u == null || !u.matches("[a-z0-9_](?:[a-z0-9._]{1,28})[a-z0-9_]")) {
            throw ApiException.badRequest("INVALID_USERNAME", "Username: 3-30 letters, digits, '.' or '_'");
        }
        return u;
    }
}
