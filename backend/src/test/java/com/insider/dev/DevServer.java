package com.insider.dev;

import java.io.IOException;
import java.io.InputStream;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.time.Clock;
import java.time.Duration;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.context.annotation.Primary;
import org.springframework.core.io.FileSystemResource;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.insider.referral.ReferralApplication;
import com.insider.referral.common.AuditService;
import com.insider.referral.common.RateLimiter;
import com.insider.referral.company.CompanyRepository;
import com.insider.referral.company.CompanyService;
import com.insider.referral.file.StorageService;
import com.insider.referral.it.TestDatabase;
import com.insider.referral.it.TestMailbox;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.profile.CandidateProfileRepository;
import com.insider.referral.profile.ReferrerProfileRepository;
import com.insider.referral.settings.SettingsService;
import com.insider.referral.user.BlacklistRepository;
import com.insider.referral.user.AppleTokenVerifier;
import com.insider.referral.user.GoogleTokenVerifier;
import com.insider.referral.user.UserRepository;
import com.insider.referral.verification.VerificationRequestRepository;
import com.insider.referral.verification.VerificationService;

/**
 * Local dev without Docker: embedded PostgreSQL + files on local disk.
 * Run with: mvn spring-boot:test-run   (test classpath only, never in the production jar)
 */
public class DevServer {
    public static void main(String[] args) {
        System.setProperty("app.admin.username", System.getProperty("app.admin.username", "admin"));
        System.setProperty("app.admin.password", System.getProperty("app.admin.password", "admin12345"));
        // local testing: new accounts skip the admin review too (same switch as the LinkedIn skip)
        if (!"false".equalsIgnoreCase(System.getenv("DEV_AUTOVERIFY"))) {
            System.setProperty("app.accounts.auto-approve", System.getProperty("app.accounts.auto-approve", "true"));
        }
        SpringApplication.from(ReferralApplication::main).with(DevConfig.class).run(args);
    }

    @TestConfiguration(proxyBeanMethods = false)
    @Import({TestDatabase.class, TestMailbox.class})
    static class DevConfig {
        static final Path ROOT = Path.of(System.getProperty("java.io.tmpdir"), "insider-referral-dev-files");

        @Bean
        @Primary
        StorageService localStorage() {
            return new StorageService() {
                @Override
                public void put(String key, InputStream data, long size, String contentType) {
                    try {
                        Path p = ROOT.resolve(key).normalize();
                        Files.createDirectories(p.getParent());
                        Files.copy(data, p, StandardCopyOption.REPLACE_EXISTING);
                    } catch (IOException e) {
                        throw new IllegalStateException(e);
                    }
                }

                @Override
                public String presignedGetUrl(String key, Duration ttl) {
                    return "/dev-files?key=" + URLEncoder.encode(key, StandardCharsets.UTF_8);
                }

                @Override
                public void delete(String key) {
                    try {
                        Path p = ROOT.resolve(key).normalize();
                        if (p.startsWith(ROOT)) Files.deleteIfExists(p);
                    } catch (IOException e) {
                        throw new IllegalStateException(e);
                    }
                }
            };
        }

        @Bean
        DevFilesController devFilesController() { return new DevFilesController(); }

        @Bean
        DevMailController devMailController() { return new DevMailController(); }

        /** Google sign-in locally: the real one when GOOGLE_CLIENT_ID is set, otherwise "dev Google" (any email). */
        @Bean
        @Primary
        GoogleTokenVerifier devGoogle(@Value("${app.google.client-id:}") String clientId) {
            if (clientId != null && !clientId.isBlank()) return new GoogleTokenVerifier.Default(clientId);
            System.out.println("[dev] Google sign-in is SIMULATED: the apps ask for an email (set GOOGLE_CLIENT_ID for real Google)");
            return new DevGoogleVerifier();
        }

        /** Sign in with Apple locally: the real one when APPLE_CLIENT_IDS is set, otherwise simulated (any email). */
        @Bean
        @Primary
        AppleTokenVerifier devApple(@Value("${app.apple.client-ids:}") String clientIds) {
            boolean simulated = clientIds == null || clientIds.isBlank();
            if (simulated) System.out.println("[dev] Sign in with Apple is SIMULATED: the apps ask for an email (set APPLE_CLIENT_IDS for real Apple)");
            return new AppleTokenVerifier.Default(clientIds, simulated);
        }

        /** Skips LinkedIn verification locally. Off with env DEV_AUTOVERIFY=false. */
        @Bean
        @Primary
        @ConditionalOnProperty(name = "dev.autoverify", havingValue = "true", matchIfMissing = true)
        VerificationService autoApproveVerification(VerificationRequestRepository repo, ReferrerProfileRepository referrers,
                                                    UserRepository users, CompanyService companyService,
                                                    CompanyRepository companies, SettingsService settings,
                                                    NotificationService notifications, AuditService audit,
                                                    RateLimiter rateLimiter, Clock clock,
                                                    CandidateProfileRepository candidates, BlacklistRepository blacklist,
                                                    @Value("${app.admin.username:admin}") String adminUsername) {
            System.out.println("[dev] LinkedIn verification is AUTO-APPROVED (set DEV_AUTOVERIFY=false for the real flow)");
            return new AutoApproveVerificationService(repo, referrers, users, companyService, companies, settings,
                    notifications, audit, rateLimiter, clock, candidates, blacklist, adminUsername);
        }
    }

    /**
     * Dev inbox: the account emails that would have been sent, newest first.
     * GET /dev-mail?to=someone@x.test. Unauthenticated: dev only.
     */
    @RestController
    static class DevMailController {
        @GetMapping("/dev-mail")
        java.util.List<TestMailbox.Mail> mail(@RequestParam(required = false) String to) {
            java.util.List<TestMailbox.Mail> out = new java.util.ArrayList<>();
            for (int i = TestMailbox.SENT.size() - 1; i >= 0; i--) {
                TestMailbox.Mail m = TestMailbox.SENT.get(i);
                if (to == null || m.to().equalsIgnoreCase(to)) out.add(m);
            }
            return out;
        }
    }

    /** Dev stand-in for signed S3 URLs. Unauthenticated: dev only. */
    @RestController
    static class DevFilesController {
        @GetMapping("/dev-files")
        ResponseEntity<FileSystemResource> get(@RequestParam String key) throws IOException {
            Path p = DevConfig.ROOT.resolve(key).normalize();
            if (!p.startsWith(DevConfig.ROOT) || !Files.exists(p)) return ResponseEntity.notFound().build();
            return ResponseEntity.ok().header("Content-Type", Files.probeContentType(p) == null ? "application/pdf" : Files.probeContentType(p))
                    .body(new FileSystemResource(p));
        }
    }
}
