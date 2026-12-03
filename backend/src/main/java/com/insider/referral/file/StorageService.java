package com.insider.referral.file;

import java.io.InputStream;
import java.time.Duration;

/** Object storage abstraction (S3 / MinIO in dev). */
public interface StorageService {
    void put(String key, InputStream data, long size, String contentType);

    /** Short-lived signed GET URL (spec 13: CVs are never publicly addressable). */
    String presignedGetUrl(String key, Duration ttl);

    /** Remove an object (account deletion). Missing objects are fine. */
    default void delete(String key) {}
}
