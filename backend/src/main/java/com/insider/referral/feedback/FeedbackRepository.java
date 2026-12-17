package com.insider.referral.feedback;

import java.util.List;

import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;

public interface FeedbackRepository extends JpaRepository<Feedback, Long> {
    List<Feedback> findByStatusOrderByCreatedAtDesc(Feedback.Status status, Pageable page);
    long countByStatus(Feedback.Status status);
    List<Feedback> findByUserIdOrderByCreatedAtDesc(Long userId, Pageable page);
    List<Feedback> findByUserIdAndReplyIsNotNullAndReplySeenAtIsNull(Long userId);
}
