package com.insider.referral.notification;

import java.time.Instant;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

/** FCM registration token of a mobile install (Android / iOS). */
@Entity
@Table(name = "device_tokens")
@Getter @Setter @NoArgsConstructor
public class DeviceToken {
    public enum Platform { ANDROID, IOS, WEB }

    /** The app's language on this phone. Versions of the app that don't send one are in English. */
    public enum Lang {
        EN, AR;

        static Lang of(String code) { return "ar".equalsIgnoreCase(code) ? AR : EN; }
    }

    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    private Long userId;
    private String token;
    @Enumerated(EnumType.STRING)
    private Platform platform;
    @Enumerated(EnumType.STRING)
    private Lang lang = Lang.EN;
    private Instant createdAt;
}
