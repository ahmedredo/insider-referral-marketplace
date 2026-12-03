package com.insider.referral.notification;

import java.util.Set;

import org.springframework.messaging.Message;
import org.springframework.messaging.MessageChannel;
import org.springframework.messaging.simp.stomp.StompHeaderAccessor;
import org.springframework.messaging.support.ChannelInterceptor;
import org.springframework.messaging.support.MessageHeaderAccessor;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.authority.SimpleGrantedAuthority;

import com.insider.referral.chat.ChatService;
import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.security.JwtService;
import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;

/**
 * Who may do what on the STOMP socket.
 * <ul>
 *   <li>CONNECT needs a valid access token of an ACTIVE account (blocked people lose the socket too, like the HTTP API).</li>
 *   <li>SUBSCRIBE only to one's own queues (/user/queue/...), never to a broker destination or a wildcard:
 *       the broker matches patterns, so "/queue/**" would otherwise receive every user's chats and notifications.</li>
 *   <li>Admins may also subscribe to the admin chat feed ({@link ChatService#ADMIN_CHAT_TOPIC}), exactly that destination.</li>
 *   <li>SEND only to the application (/app/...), never straight into a broker queue (that would let anyone
 *       push forged messages to other people).</li>
 * </ul>
 */
public class StompAccessInterceptor implements ChannelInterceptor {
    static final Set<String> USER_QUEUES = Set.of(
            "/user/queue/notifications", "/user/queue/chat", "/user/queue/chat-read", "/user/queue/chat-typing");

    private final JwtService jwt;
    private final UserRepository users;

    public StompAccessInterceptor(JwtService jwt, UserRepository users) {
        this.jwt = jwt;
        this.users = users;
    }

    @Override
    public Message<?> preSend(Message<?> message, MessageChannel channel) {
        StompHeaderAccessor acc = MessageHeaderAccessor.getAccessor(message, StompHeaderAccessor.class);
        if (acc == null || acc.getCommand() == null) return message;
        switch (acc.getCommand()) {
            case CONNECT -> {
                String header = acc.getFirstNativeHeader("Authorization");
                if (header == null || !header.startsWith("Bearer ")) throw new AccessDeniedException("Missing token");
                AuthPrincipal p = jwt.parse(header.substring(7));
                boolean active = users.findById(p.id()).map(u -> u.getStatus() == User.Status.ACTIVE).orElse(false);
                if (!active) throw new AccessDeniedException("Account not active");
                var auth = new UsernamePasswordAuthenticationToken(String.valueOf(p.id()), null,
                        p.roles().stream().map(r -> new SimpleGrantedAuthority("ROLE_" + r.name())).toList());
                acc.setUser(auth); // principal name = user id -> /user/{id}/queue/...
            }
            case SUBSCRIBE -> {
                requireUser(acc);
                String dest = acc.getDestination();
                if (dest != null && dest.equals(ChatService.ADMIN_CHAT_TOPIC) && isAdmin(acc)) return message;
                if (dest == null || !USER_QUEUES.contains(dest)) throw new AccessDeniedException("Not allowed to subscribe here");
            }
            case SEND -> {
                requireUser(acc);
                String dest = acc.getDestination();
                if (dest == null || !dest.startsWith("/app/")) throw new AccessDeniedException("Not allowed to send here");
            }
            default -> { }
        }
        return message;
    }

    private static boolean isAdmin(StompHeaderAccessor acc) {
        return acc.getUser() instanceof Authentication a
                && a.getAuthorities().stream().anyMatch(g -> "ROLE_ADMIN".equals(g.getAuthority()));
    }

    private static void requireUser(StompHeaderAccessor acc) {
        if (acc.getUser() == null) throw new AccessDeniedException("Not connected");
    }
}
