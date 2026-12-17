package com.insider.referral.settings;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/** Links the apps show to everyone ("Follow us" in settings); set by the admins. Empty: not shown. */
@RestController
@RequestMapping("/api/v1/public")
public class PublicLinksController {
    public record Links(String instagram, String facebook) {}

    private final SettingsService settings;

    public PublicLinksController(SettingsService settings) { this.settings = settings; }

    @GetMapping("/links")
    public Links links() {
        return new Links(blankToNull(settings.get(SettingKey.SOCIAL_INSTAGRAM_URL)), blankToNull(settings.get(SettingKey.SOCIAL_FACEBOOK_URL)));
    }

    private static String blankToNull(String s) { return s == null || s.isBlank() ? null : s.trim(); }
}
