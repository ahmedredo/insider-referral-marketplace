package com.insider.referral.notification;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import java.security.Principal;
import java.util.List;
import java.util.Optional;

import org.junit.jupiter.api.Test;
import org.springframework.messaging.Message;
import org.springframework.messaging.simp.stomp.StompCommand;
import org.springframework.messaging.simp.stomp.StompHeaderAccessor;
import org.springframework.messaging.support.MessageBuilder;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;

import com.insider.referral.chat.ChatService;

import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.security.JwtService;
import com.insider.referral.user.Role;
import com.insider.referral.user.User;
import com.insider.referral.user.UserRepository;

/** The socket: only active accounts connect, only to their own queues, and only send to the application. */
class StompAccessInterceptorTest {
    private final JwtService jwt = mock(JwtService.class);
    private final UserRepository users = mock(UserRepository.class);
    private final StompAccessInterceptor interceptor = new StompAccessInterceptor(jwt, users);
    private final Principal me = () -> "7";

    private Message<byte[]> frame(StompCommand cmd, String destination, Principal user, String auth) {
        StompHeaderAccessor acc = StompHeaderAccessor.create(cmd);
        if (destination != null) acc.setDestination(destination);
        if (user != null) acc.setUser(user);
        if (auth != null) acc.setNativeHeader("Authorization", auth);
        acc.setLeaveMutable(true);
        return MessageBuilder.createMessage(new byte[0], acc.getMessageHeaders());
    }

    private void account(User.Status status) {
        User u = new User();
        u.setStatus(status);
        when(jwt.parse(anyString())).thenReturn(new AuthPrincipal(7L, Role.CANDIDATE));
        when(users.findById(7L)).thenReturn(Optional.of(u));
    }

    @Test
    void activeAccountConnects() {
        account(User.Status.ACTIVE);
        Message<?> out = interceptor.preSend(frame(StompCommand.CONNECT, null, null, "Bearer t"), null);
        assertThat(StompHeaderAccessor.wrap(out).getUser().getName()).isEqualTo("7");
    }

    @Test
    void blockedAccountOrNoTokenCannotConnect() {
        account(User.Status.BLOCKED);
        assertThatThrownBy(() -> interceptor.preSend(frame(StompCommand.CONNECT, null, null, "Bearer t"), null))
                .isInstanceOf(AccessDeniedException.class);
        assertThatThrownBy(() -> interceptor.preSend(frame(StompCommand.CONNECT, null, null, null), null))
                .isInstanceOf(AccessDeniedException.class);
    }

    @Test
    void subscribeOnlyToOwnQueues() {
        for (String ok : StompAccessInterceptor.USER_QUEUES) {
            interceptor.preSend(frame(StompCommand.SUBSCRIBE, ok, me, null), null);
        }
        for (String bad : new String[] {"/queue/**", "/topic/**", "/queue/chat-user1a2b", "/user/queue/**", "/user/9/queue/chat", "/app/x", null}) {
            assertThatThrownBy(() -> interceptor.preSend(frame(StompCommand.SUBSCRIBE, bad, me, null), null))
                    .as(bad).isInstanceOf(AccessDeniedException.class);
        }
        assertThatThrownBy(() -> interceptor.preSend(frame(StompCommand.SUBSCRIBE, "/user/queue/chat", null, null), null))
                .isInstanceOf(AccessDeniedException.class);   // not connected
    }

    @Test
    void onlyAdminsFollowTheAdminChatFeed() {
        var admin = new UsernamePasswordAuthenticationToken("1", null, List.of(new SimpleGrantedAuthority("ROLE_ADMIN")));
        var seeker = new UsernamePasswordAuthenticationToken("7", null, List.of(new SimpleGrantedAuthority("ROLE_CANDIDATE")));
        interceptor.preSend(frame(StompCommand.SUBSCRIBE, ChatService.ADMIN_CHAT_TOPIC, admin, null), null);
        for (Principal p : new Principal[] {seeker, me}) {
            assertThatThrownBy(() -> interceptor.preSend(frame(StompCommand.SUBSCRIBE, ChatService.ADMIN_CHAT_TOPIC, p, null), null))
                    .isInstanceOf(AccessDeniedException.class);
        }
        // exactly that destination: no patterns, even for admins
        for (String bad : new String[] {"/topic/admin/**", "/topic/admin/*", "/topic/**", "/queue/**"}) {
            assertThatThrownBy(() -> interceptor.preSend(frame(StompCommand.SUBSCRIBE, bad, admin, null), null))
                    .as(bad).isInstanceOf(AccessDeniedException.class);
        }
    }

    @Test
    void sendOnlyToTheApplication() {
        interceptor.preSend(frame(StompCommand.SEND, "/app/chat/5/typing", me, null), null);
        for (String bad : new String[] {"/queue/notifications-user1a2b", "/topic/x", "/user/9/queue/chat", null}) {
            assertThatThrownBy(() -> interceptor.preSend(frame(StompCommand.SEND, bad, me, null), null))
                    .as(bad).isInstanceOf(AccessDeniedException.class);
        }
        assertThatThrownBy(() -> interceptor.preSend(frame(StompCommand.SEND, "/app/chat/5/typing", null, null), null))
                .isInstanceOf(AccessDeniedException.class);
    }
}
