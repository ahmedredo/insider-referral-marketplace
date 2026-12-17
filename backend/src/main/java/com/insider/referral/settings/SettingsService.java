package com.insider.referral.settings;

import java.math.BigDecimal;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;

@Service
public class SettingsService {
    private final SettingRepository repo;
    private final Map<SettingKey, String> cache = new ConcurrentHashMap<>();
    private volatile boolean loaded;
    /** Our LinkedIn page (app.linkedin-page-url / LINKEDIN_PAGE_URL); the default for PLATFORM_LINKEDIN_URL. */
    private final String linkedinPageUrl;

    public SettingsService(SettingRepository repo) { this(repo, ""); }

    @Autowired
    public SettingsService(SettingRepository repo, @Value("${app.linkedin-page-url:}") String linkedinPageUrl) {
        this.repo = repo;
        this.linkedinPageUrl = linkedinPageUrl == null ? "" : linkedinPageUrl.strip();
    }

    public String get(SettingKey key) {
        ensureLoaded();
        String fallback = key == SettingKey.PLATFORM_LINKEDIN_URL && !linkedinPageUrl.isEmpty() ? linkedinPageUrl : key.defaultValue();
        return cache.getOrDefault(key, fallback);
    }

    public int getInt(SettingKey key) { return Integer.parseInt(get(key).trim()); }
    public long getLong(SettingKey key) { return Long.parseLong(get(key).trim()); }
    public boolean getBool(SettingKey key) { return Boolean.parseBoolean(get(key).trim()); }
    public BigDecimal getDecimal(SettingKey key) { return new BigDecimal(get(key).trim()); }
    public List<Integer> getIntList(SettingKey key) {
        return Arrays.stream(get(key).split(",")).map(String::trim).filter(s -> !s.isEmpty()).map(Integer::parseInt).toList();
    }

    public Map<String, String> all() {
        Map<String, String> out = new LinkedHashMap<>();
        for (SettingKey k : SettingKey.values()) out.put(k.key(), get(k));
        return out;
    }

    /** A value the server keeps for itself (not one of the admin form's settings), or null. */
    public String internal(String key) {
        return repo.findById(key).map(Setting::getValue).orElse(null);
    }

    @Transactional
    public void putInternal(String key, String value) {
        repo.save(new Setting(key, value));
    }

    @Transactional
    public Map<String, String> update(Map<String, String> values) {
        values.forEach((k, v) -> {
            SettingKey key = SettingKey.fromKey(k);
            if (key == null) throw ApiException.badRequest("UNKNOWN_SETTING", "Unknown setting " + k);
            validate(key, v);
            String clean = clean(key, v);
            repo.save(new Setting(key.key(), clean));
            cache.put(key, clean);
        });
        return all();
    }

    /**
     * The platform's InstaPay details reach every payer, so they get the same checks as a referrer's: the name as
     * InstaPay shows it (upper-cased), a number or InstaPay address, and only an InstaPay link (ipn.eg).
     */
    private static String clean(SettingKey key, String v) {
        String s = v == null ? "" : v.trim();
        return switch (key) {
            case PLATFORM_INSTAPAY_NAME -> {
                String name = com.insider.referral.profile.InstapayName.normalize(s);
                yield name == null ? "" : name;
            }
            case PLATFORM_INSTAPAY -> {
                if (!s.isEmpty() && !s.matches("[0-9a-zA-Z@._+-]{4,64}")) {
                    throw ApiException.badRequest("INVALID_INSTAPAY", "Write the InstaPay number or address, e.g. 01012345678 or name@instapay");
                }
                yield s;
            }
            case PLATFORM_INSTAPAY_LINK -> {
                if (!s.isEmpty() && !s.matches("https://ipn\\.eg/[^\\s]{1,200}")) {
                    throw ApiException.badRequest("INVALID_INSTAPAY_LINK", "Paste the InstaPay payment link, e.g. https://ipn.eg/S/name/instapay/AbC123");
                }
                yield s;
            }
            case SOCIAL_INSTAGRAM_URL -> {
                if (!s.isEmpty() && !s.matches("https://(www\\.)?instagram\\.com/[^\\s]{1,200}")) {
                    throw ApiException.badRequest("INVALID_INSTAGRAM_URL", "Paste the Instagram page link, e.g. https://www.instagram.com/prolink");
                }
                yield s;
            }
            case SOCIAL_FACEBOOK_URL -> {
                if (!s.isEmpty() && !s.matches("https://((www|m)\\.)?(facebook|fb)\\.com/[^\\s]{1,200}")) {
                    throw ApiException.badRequest("INVALID_FACEBOOK_URL", "Paste the Facebook page link, e.g. https://www.facebook.com/prolink");
                }
                yield s;
            }
            default -> v;
        };
    }

    private void validate(SettingKey key, String v) {
        try {
            String d = key.defaultValue();
            if (d.matches("-?\\d+")) Long.parseLong(v.trim());
            else if (d.equals("true") || d.equals("false")) {
                if (!v.equals("true") && !v.equals("false")) throw new IllegalArgumentException();
            }
        } catch (RuntimeException e) {
            throw ApiException.badRequest("INVALID_SETTING", "Invalid value for " + key.key());
        }
    }

    private void ensureLoaded() {
        if (loaded) return;
        synchronized (this) {
            if (loaded) return;
            for (Setting s : repo.findAll()) {
                SettingKey k = SettingKey.fromKey(s.getKey());
                if (k != null) cache.put(k, s.getValue());
            }
            loaded = true;
        }
    }
}
