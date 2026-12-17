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

    /**
     * Only the number on the app icon (iPhone), after something was read. Android shows its own count from the
     * notifications still in the tray.
     */
    default void sendBadge(String deviceToken, int badge) {}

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
                case "log" -> new PushSender() {
                    @Override
                    public void send(String token, String title, String body, Map<String, String> data) {
                        log.info("[DEV PUSH] {} -> {} / {} {}", token, title, body, data);
                    }

                    @Override
                    public void sendBadge(String token, int badge) { log.info("[DEV PUSH] {} -> badge {}", token, badge); }
                };
                default -> throw new IllegalStateException("Unknown app.push.provider: " + provider);
            };
        }

        static Integer badgeOf(Map<String, String> data) {
            try {
                return data.containsKey("badge") ? Integer.valueOf(data.get("badge")) : null;
            } catch (NumberFormatException e) {
                return null;
            }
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

            return new PushSender() {
                @Override
                public void send(String token, String title, String body, Map<String, String> data) {
                    // one entry per notification in the phone's tray: a later push for the same chat or request
                    // replaces the earlier one instead of stacking up (all of a referrer's chats share one)
                    String collapse = data.containsKey("collapse") ? data.get("collapse") : "n" + data.getOrDefault("notificationId", "");
                    Map<String, Object> android = new java.util.HashMap<>(Map.of("tag", collapse));
                    Map<String, Object> aps = new java.util.HashMap<>(Map.of("sound", "default"));
                    Integer badge = badgeOf(data);
                    if (badge != null) {
                        android.put("notification_count", badge);
                        aps.put("badge", badge);
                    }
                    post(Map.of("message", Map.of(
                            "token", token,
                            "notification", Map.of("title", title, "body", body),
                            "data", data,
                            "android", Map.of("priority", "high", "notification", android),
                            "apns", Map.of("headers", Map.of("apns-collapse-id", collapse), "payload", Map.of("aps", aps)))));
                }

                @Override
                public void sendBadge(String token, int badge) {
                    // nothing shown and no sound: only the number on the icon changes
                    post(Map.of("message", Map.of(
                            "token", token,
                            "apns", Map.of("headers", Map.of("apns-push-type", "alert", "apns-priority", "5"),
                                    "payload", Map.of("aps", Map.of("badge", badge))))));
                }

                private void post(Map<String, Object> message) {
                    try {
                        credentials.refreshIfExpired();
                        String accessToken = credentials.getAccessToken().getTokenValue();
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
                }
            };
        }
    }
}
