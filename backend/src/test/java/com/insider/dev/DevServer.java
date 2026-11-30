package com.insider.dev;

import java.io.IOException;
import java.io.InputStream;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.time.Duration;

import org.springframework.boot.SpringApplication;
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
import com.insider.referral.file.StorageService;
import com.insider.referral.it.TestDatabase;

/**
 * Local dev without Docker: embedded PostgreSQL + files on local disk.
 * Run with: mvn spring-boot:test-run   (test classpath only, never in the production jar)
 */
public class DevServer {
    public static void main(String[] args) {
        System.setProperty("app.admin.username", System.getProperty("app.admin.username", "admin"));
        System.setProperty("app.admin.password", System.getProperty("app.admin.password", "admin12345"));
        SpringApplication.from(ReferralApplication::main).with(DevConfig.class).run(args);
    }

    @TestConfiguration(proxyBeanMethods = false)
    @Import(TestDatabase.class)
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
            };
        }

        @Bean
        DevFilesController devFilesController() { return new DevFilesController(); }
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
