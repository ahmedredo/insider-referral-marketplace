package com.insider.referral.notification;

import java.util.List;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Configuration;
import org.springframework.messaging.Message;
import org.springframework.messaging.MessageChannel;
import org.springframework.messaging.simp.config.ChannelRegistration;
import org.springframework.messaging.simp.config.MessageBrokerRegistry;
import org.springframework.messaging.simp.stomp.StompCommand;
import org.springframework.messaging.simp.stomp.StompHeaderAccessor;
import org.springframework.messaging.support.ChannelInterceptor;
import org.springframework.messaging.support.MessageHeaderAccessor;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.web.socket.config.annotation.EnableWebSocketMessageBroker;
import org.springframework.web.socket.config.annotation.StompEndpointRegistry;
import org.springframework.web.socket.config.annotation.WebSocketMessageBrokerConfigurer;

import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.security.JwtService;

/**
 * STOMP over WebSocket at /ws. Clients send "Authorization: Bearer <jwt>" in the CONNECT frame
 * and subscribe to /user/queue/notifications (and later /user/queue/chat).
 */
@Configuration
@EnableWebSocketMessageBroker
public class WebSocketConfig implements WebSocketMessageBrokerConfigurer {
    private final JwtService jwt;
    private final List<String> origins;

    private final String relayHost;
    private final int relayPort;
    private final String relayLogin;
    private final String relayPasscode;

    public WebSocketConfig(JwtService jwt, @Value("${app.cors.origins:http://localhost:4200}") List<String> origins,
                           @Value("${app.ws.relay.host:}") String relayHost,
                           @Value("${app.ws.relay.port:61613}") int relayPort,
                           @Value("${app.ws.relay.login:guest}") String relayLogin,
                           @Value("${app.ws.relay.passcode:guest}") String relayPasscode) {
        this.jwt = jwt;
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
            registry.enableSimpleBroker("/queue", "/topic");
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
        registration.interceptors(new ChannelInterceptor() {
            @Override
            public Message<?> preSend(Message<?> message, MessageChannel channel) {
                StompHeaderAccessor acc = MessageHeaderAccessor.getAccessor(message, StompHeaderAccessor.class);
                if (acc != null && StompCommand.CONNECT.equals(acc.getCommand())) {
                    String header = acc.getFirstNativeHeader("Authorization");
                    if (header == null || !header.startsWith("Bearer ")) {
                        throw new IllegalArgumentException("Missing token");
                    }
                    AuthPrincipal p = jwt.parse(header.substring(7));
                    var auth = new UsernamePasswordAuthenticationToken(String.valueOf(p.id()), null,
                            p.roles().stream().map(r -> new SimpleGrantedAuthority("ROLE_" + r.name())).toList());
                    acc.setUser(auth); // principal name = user id -> /user/{id}/queue/...
                }
                return message;
            }
        });
    }
}
