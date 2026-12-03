package com.insider.referral.notification;

import java.util.List;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Configuration;
import org.springframework.messaging.simp.config.ChannelRegistration;
import org.springframework.messaging.simp.config.MessageBrokerRegistry;
import org.springframework.scheduling.concurrent.ThreadPoolTaskScheduler;
import org.springframework.web.socket.config.annotation.EnableWebSocketMessageBroker;
import org.springframework.web.socket.config.annotation.StompEndpointRegistry;
import org.springframework.web.socket.config.annotation.WebSocketMessageBrokerConfigurer;

import com.insider.referral.security.JwtService;
import com.insider.referral.user.UserRepository;

/**
 * STOMP over WebSocket at /ws. Clients send "Authorization: Bearer <jwt>" in the CONNECT frame
 * and subscribe to /user/queue/notifications (and later /user/queue/chat).
 */
@Configuration
@EnableWebSocketMessageBroker
public class WebSocketConfig implements WebSocketMessageBrokerConfigurer {
    private final JwtService jwt;
    private final UserRepository users;
    private final List<String> origins;

    private final String relayHost;
    private final int relayPort;
    private final String relayLogin;
    private final String relayPasscode;

    public WebSocketConfig(JwtService jwt, UserRepository users, @Value("${app.cors.origins:http://localhost:4200}") List<String> origins,
                           @Value("${app.ws.relay.host:}") String relayHost,
                           @Value("${app.ws.relay.port:61613}") int relayPort,
                           @Value("${app.ws.relay.login:guest}") String relayLogin,
                           @Value("${app.ws.relay.passcode:guest}") String relayPasscode) {
        this.jwt = jwt;
        this.users = users;
        this.origins = origins;
        this.relayHost = relayHost;
        this.relayPort = relayPort;
        this.relayLogin = relayLogin;
        this.relayPasscode = relayPasscode;
    }

    @Override
    public void registerStompEndpoints(StompEndpointRegistry registry) {
        registry.addEndpoint("/ws").setAllowedOrigins(origins.toArray(String[]::new));
    }

    /**
     * One instance: in-memory broker. Several instances: set app.ws.relay.host to a STOMP broker
     * (RabbitMQ with the STOMP plugin) so a message reaches users connected to any instance.
     */
    @Override
    public void configureMessageBroker(MessageBrokerRegistry registry) {
        if (relayHost.isBlank()) {
            // heart-beats every 10s keep idle sockets alive through Wi-Fi / mobile NAT and proxies, and let clients
            // notice a dead socket (no beat for a while) and reconnect instead of silently missing messages
            ThreadPoolTaskScheduler beats = new ThreadPoolTaskScheduler();
            beats.setPoolSize(1);
            beats.setThreadNamePrefix("ws-heartbeat-");
            beats.setDaemon(true);
            beats.initialize();
            registry.enableSimpleBroker("/queue", "/topic").setHeartbeatValue(new long[] {10_000, 10_000}).setTaskScheduler(beats);
        } else {
            registry.enableStompBrokerRelay("/queue", "/topic")
                    .setRelayHost(relayHost).setRelayPort(relayPort)
                    .setClientLogin(relayLogin).setClientPasscode(relayPasscode)
                    .setSystemLogin(relayLogin).setSystemPasscode(relayPasscode);
        }
        registry.setApplicationDestinationPrefixes("/app");
        registry.setUserDestinationPrefix("/user");
    }

    @Override
    public void configureClientInboundChannel(ChannelRegistration registration) {
        registration.interceptors(new StompAccessInterceptor(jwt, users));
    }
}
