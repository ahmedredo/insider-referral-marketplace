package com.insider.referral.notification;

import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.List;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.google.auth.oauth2.GoogleCredentials;

/**
 * Mobile push (spec 10). {@code app.push.provider}:
 * <ul>
 *   <li>{@code log} (default): logs only, so local dev needs no Firebase project.</li>
 *   <li>{@code fcm}: Firebase Cloud Messaging HTTP v1 (covers Android and iOS/APNs). Set
 *       {@code app.push.fcm.credentials-file} to a Firebase service-account JSON.</li>
 * </ul>
 * The data map carries a deep link, e.g. {"link": "/requests/42"}, which the app opens on tap.
 */
public interface PushSender {
    /** @throws InvalidTokenException when the device token is no longer valid (app uninstalled, token rotated). */
    void send(String deviceToken, String title, String body, Map<String, String> data);

    class InvalidTokenException extends RuntimeException {
        public InvalidTokenException(String message) { super(message); }
    }

    @Configuration
    class Config {
        private static final Logger log = LoggerFactory.getLogger(PushSender.class);

        @Bean
        PushSender pushSender(@Value("${app.push.provider:log}") String provider,
                              @Value("${app.push.fcm.credentials-file:}") String credentialsFile,
                              ObjectMapper mapper) throws IOException {
            return switch (provider) {
                case "fcm" -> fcm(credentialsFile, mapper);
                case "log" -> (token, title, body, data) -> log.debug("[DEV PUSH] {} -> {} / {} {}", token, title, body, data);
                default -> throw new IllegalStateException("Unknown app.push.provider: " + provider);
            };
        }

        private static PushSender fcm(String credentialsFile, ObjectMapper mapper) throws IOException {
            if (credentialsFile.isBlank()) throw new IllegalStateException("app.push.fcm.credentials-file must be set");
            String projectId;
            try (InputStream in = new FileInputStream(credentialsFile)) {
                projectId = mapper.readTree(in).path("project_id").asText();
            }
            GoogleCredentials credentials;
            try (InputStream in = new FileInputStream(credentialsFile)) {
                credentials = GoogleCredentials.fromStream(in)
                        .createScoped(List.of("https://www.googleapis.com/auth/firebase.messaging"));
            }
            URI uri = URI.create("https://fcm.googleapis.com/v1/projects/" + projectId + "/messages:send");
            HttpClient http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(10)).build();
            log.info("FCM push enabled for project {}", projectId);

            return (token, title, body, data) -> {
                try {
                    credentials.refreshIfExpired();
                    String accessToken = credentials.getAccessToken().getTokenValue();
                    // one entry per notification in the phone's tray: a later push for the same chat or request
                    // replaces the earlier one instead of stacking up
                    String collapse = "n" + data.getOrDefault("notificationId", "");
                    Map<String, Object> message = Map.of("message", Map.of(
                            "token", token,
                            "notification", Map.of("title", title, "body", body),
                            "data", data,
                            "android", Map.of("priority", "high", "notification", Map.of("tag", collapse)),
                            "apns", Map.of("headers", Map.of("apns-collapse-id", collapse),
                                    "payload", Map.of("aps", Map.of("sound", "default")))));
                    HttpResponse<String> res = http.send(HttpRequest.newBuilder(uri)
                            .header("Authorization", "Bearer " + accessToken)
                            .header("Content-Type", "application/json; charset=UTF-8")
                            .POST(HttpRequest.BodyPublishers.ofString(mapper.writeValueAsString(message))).build(),
                            HttpResponse.BodyHandlers.ofString());
                    if (res.statusCode() == 200) return;
                    JsonNode err = mapper.readTree(res.body()).path("error");
                    String status = err.path("status").asText();
                    if (res.statusCode() == 404 || "NOT_FOUND".equals(status) || "UNREGISTERED".equals(status)
                            || res.body().contains("UNREGISTERED")) {
                        throw new InvalidTokenException(status);
                    }
                    throw new IllegalStateException("FCM error " + res.statusCode() + ": " + err.path("message").asText());
                } catch (IOException e) {
                    throw new IllegalStateException("FCM unreachable", e);
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    throw new IllegalStateException(e);
                }
            };
        }
    }
}
