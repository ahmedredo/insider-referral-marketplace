package com.insider.referral.chat;

import java.security.Principal;
import java.util.List;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.messaging.handler.annotation.DestinationVariable;
import org.springframework.messaging.handler.annotation.MessageMapping;
import org.springframework.security.authentication.AbstractAuthenticationToken;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.stereotype.Controller;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.request.ReferralRequestService.Actor;
import com.insider.referral.request.RequestActors;
import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.user.Role;

@RestController
@RequestMapping("/api/v1")
public class ChatController {
    private final ChatService chat;
    private final RequestActors actors;

    public ChatController(ChatService chat, RequestActors actors) {
        this.chat = chat;
        this.actors = actors;
    }


    /** {@code afterId} lets clients fetch only what they missed (e.g. after a WebSocket reconnect). */
    @GetMapping("/requests/{id}/chat")
    public List<ChatService.ChatMessageDto> list(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                                 @RequestParam(required = false) Long afterId) {
        return chat.list(actors.forRequest(me, id), id, afterId);
    }

    @PostMapping("/requests/{id}/chat")
    @ResponseStatus(HttpStatus.CREATED)
    public ChatService.ChatMessageDto send(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                           @RequestBody ChatService.SendMessage body) {
        return chat.send(actors.forRequest(me, id), id, body);
    }

    @PatchMapping("/requests/{id}/chat/{messageId}")
    public ChatService.ChatMessageDto edit(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                           @PathVariable Long messageId, @RequestBody ChatService.EditMessage body) {
        return chat.edit(actors.forRequest(me, id), id, messageId, body);
    }

    @DeleteMapping("/requests/{id}/chat/{messageId}")
    public ChatService.ChatMessageDto delete(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                             @PathVariable Long messageId) {
        return chat.delete(actors.forRequest(me, id), id, messageId);
    }

    /** "I've read up to here" (or to the end when no id is given). */
    @PostMapping("/requests/{id}/chat/read")
    public ChatService.ReadReceipt read(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                        @RequestBody(required = false) ChatService.MarkRead body) {
        return chat.markRead(actors.forRequest(me, id), id, body == null ? null : body.lastMessageId());
    }

    /**
     * Conversations, newest first. Each side keeps its own: {@code as=CANDIDATE} or {@code as=REFERRER} lists only the
     * chats where the caller is on that side (the app shows the side its mode is in); without it, every side they hold.
     */
    @GetMapping("/chats")
    public List<ChatService.ChatSummary> inbox(@AuthenticationPrincipal AuthPrincipal me, @RequestParam(required = false) Role as) {
        return chat.inbox(me.id(), sides(me, as));
    }

    @GetMapping("/chats/unread-count")
    public Map<String, Long> unread(@AuthenticationPrincipal AuthPrincipal me, @RequestParam(required = false) Role as) {
        return Map.of("count", sides(me, as).stream().mapToLong(chat::unreadTotal).sum());
    }

    private static List<Actor> sides(AuthPrincipal me, Role as) {
        List<Actor> out = new java.util.ArrayList<>();
        if (me.has(Role.CANDIDATE) && (as == null || as == Role.CANDIDATE)) out.add(Actor.candidate(me.id()));
        if (me.has(Role.REFERRER) && (as == null || as == Role.REFERRER)) out.add(Actor.referrer(me.id()));
        return out;
    }

    /** STOMP: clients SEND to /app/chat/{id}/typing while writing; the other party gets /user/queue/chat-typing. */
    @Controller
    static class TypingController {
        private final ChatService chat;
        private final RequestActors actors;

        TypingController(ChatService chat, RequestActors actors) {
            this.chat = chat;
            this.actors = actors;
        }

        @MessageMapping("/chat/{requestId}/typing")
        public void typing(@DestinationVariable Long requestId, Principal principal) {
            if (!(principal instanceof AbstractAuthenticationToken auth) || auth.getAuthorities().isEmpty()) return;
            try {
                java.util.Set<Role> roles = new java.util.HashSet<>();
                auth.getAuthorities().forEach(a -> roles.add(Role.valueOf(a.getAuthority().replaceFirst("^ROLE_", ""))));
                AuthPrincipal p = new AuthPrincipal(Long.valueOf(auth.getName()), roles.iterator().next(), roles);
                chat.typing(actors.forRequest(p, requestId), requestId);
            } catch (RuntimeException ignored) {
                // not part of this chat, or a malformed principal: nothing to do for a typing hint
            }
        }
    }
}
