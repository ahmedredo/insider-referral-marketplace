package com.insider.referral.chat;

import java.time.Instant;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;

public interface ChatMessageRepository extends JpaRepository<ChatMessage, Long> {
    List<ChatMessage> findByRequestIdOrderByCreatedAtAscIdAsc(Long requestId);

    @Query("select m from ChatMessage m where m.requestId = :requestId and m.id > :afterId order by m.id")
    List<ChatMessage> findAfter(Long requestId, Long afterId);

    Optional<ChatMessage> findByIdAndRequestId(Long id, Long requestId);

    @Query("select max(m.id) from ChatMessage m where m.requestId = :requestId")
    Long maxId(Long requestId);

    /** The newest message of each conversation. */
    @Query("select m from ChatMessage m where m.id in (select max(x.id) from ChatMessage x where x.requestId in :requestIds group by x.requestId)")
    List<ChatMessage> lastMessages(Collection<Long> requestIds);

    // ----------------------------------------------------------------- read positions (table chat_reads)

    /** Moves the read position forward (never back). */
    @Modifying
    @Query(value = """
            insert into chat_reads (request_id, user_id, last_read_message_id, updated_at) values (:requestId, :userId, :messageId, :now)
            on conflict (request_id, user_id) do update
               set last_read_message_id = greatest(chat_reads.last_read_message_id, excluded.last_read_message_id),
                   updated_at = excluded.updated_at
            """, nativeQuery = true)
    int markRead(Long requestId, Long userId, Long messageId, Instant now);

    @Query(value = "select coalesce(max(last_read_message_id), 0) from chat_reads where request_id = :requestId and user_id = :userId",
            nativeQuery = true)
    long lastRead(Long requestId, Long userId);

    /** Rows of (request id, unread count): messages from others after the user's read position. */
    @Query(value = """
            select m.request_id, count(*) from chat_messages m
            left join chat_reads cr on cr.request_id = m.request_id and cr.user_id = :userId
            where m.request_id in (:requestIds) and m.sender_id <> :userId and m.deleted_at is null
              and m.id > coalesce(cr.last_read_message_id, 0)
            group by m.request_id
            """, nativeQuery = true)
    List<Object[]> unreadByRequest(Collection<Long> requestIds, Long userId);

    /** Unread messages across the user's chats on one side (as candidate or as referrer). */
    @Query(value = """
            select count(*) from chat_messages m
            join referral_requests r on r.id = m.request_id
            left join chat_reads cr on cr.request_id = m.request_id and cr.user_id = :userId
            where (case when :asCandidate then r.candidate_id else r.referrer_id end) = :userId
              and r.status <> 'REQUESTED' and m.sender_id <> :userId and m.deleted_at is null
              and m.id > coalesce(cr.last_read_message_id, 0)
            """, nativeQuery = true)
    long unreadTotal(Long userId, boolean asCandidate);
}
