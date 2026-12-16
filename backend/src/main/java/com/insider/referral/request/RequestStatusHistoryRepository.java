package com.insider.referral.request;

import java.util.List;
import java.util.Optional;

import org.springframework.data.jpa.repository.JpaRepository;

public interface RequestStatusHistoryRepository extends JpaRepository<RequestStatusHistory, Long> {
    List<RequestStatusHistory> findByRequestIdOrderByCreatedAtAscIdAsc(Long requestId);

    Optional<RequestStatusHistory> findFirstByRequestIdAndToStatusOrderByCreatedAtDescIdDesc(Long requestId, RequestStatus toStatus);
}
