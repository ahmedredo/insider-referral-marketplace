package com.insider.referral.user;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

/** Deletes sessions (refresh tokens) that can no longer be used, every night. */
@Component
public class SessionCleanup {
    private static final Logger log = LoggerFactory.getLogger(SessionCleanup.class);

    private final RefreshTokenRepository tokens;
    private final Clock clock;

    public SessionCleanup(RefreshTokenRepository tokens, Clock clock) {
        this.tokens = tokens;
        this.clock = clock;
    }

    @Scheduled(cron = "0 15 3 * * *", zone = "Africa/Cairo")
    @Transactional
    public int purge() {
        Instant now = Instant.now(clock);
        int n = tokens.purge(now, now.minus(Duration.ofDays(7)));
        if (n > 0) log.info("Removed {} old sessions", n);
        return n;
    }
}
