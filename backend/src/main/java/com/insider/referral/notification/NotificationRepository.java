package com.insider.referral.notification;

import java.time.Instant;
import java.util.List;
import java.util.Optional;

import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;

public interface NotificationRepository extends JpaRepository<Notification, Long> {
    List<Notification> findByUserIdOrderByCreatedAtDesc(Long userId, Pageable page);
    long countByUserIdAndReadAtIsNull(Long userId);
    List<Notification> findByUserIdAndTypeNotOrderByCreatedAtDesc(Long userId, NotificationType type, Pageable page);
    long countByUserIdAndReadAtIsNullAndTypeNot(Long userId, NotificationType type);
    Optional<Notification> findByIdAndUserId(Long id, Long userId);
    Optional<Notification> findFirstByUserIdAndGroupKeyOrderByIdDesc(Long userId, String groupKey);
    Optional<Notification> findFirstByUserIdAndGroupKeyAndReadAtIsNullOrderByIdDesc(Long userId, String groupKey);

    @Modifying
    @Query("update Notification n set n.readAt = :now where n.userId = :userId and n.groupKey = :groupKey and n.readAt is null")
    int markGroupRead(Long userId, String groupKey, Instant now);

    @Modifying
    @Query("update Notification n set n.readAt = :now where n.userId = :userId and n.readAt is null")
    int markAllRead(Long userId, Instant now);
}
