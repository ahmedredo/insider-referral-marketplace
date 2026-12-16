package com.insider.referral.it;

import java.io.IOException;

import javax.sql.DataSource;

import org.springframework.boot.jdbc.DataSourceBuilder;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.testcontainers.DockerClientFactory;
import org.testcontainers.containers.PostgreSQLContainer;

import io.zonky.test.db.postgres.embedded.EmbeddedPostgres;

/**
 * Real PostgreSQL for integration tests: Testcontainers when Docker is available (CI),
 * otherwise embedded PostgreSQL binaries so the suite still runs on a dev box without Docker.
 */
@TestConfiguration(proxyBeanMethods = false)
public class TestDatabase {
    private static DataSource shared;

    @Bean
    public DataSource dataSource() throws IOException {
        return get();
    }

    /**
     * Our own InstaPay, as an admin sets it on the live site: "paid through ProLink" needs it. The name is given the
     * way an admin might type it; the server saves it as InstaPay shows it (PROLINK T***).
     */
    @Bean
    public org.springframework.boot.ApplicationRunner platformInstapay(com.insider.referral.settings.SettingsService settings) {
        return args -> settings.update(java.util.Map.of(
                "payment.platformInstapay", "01112223334", "payment.platformInstapayName", " prolink  t*** ",
                "payment.platformInstapayLink", "https://ipn.eg/S/prolink/instapay/Ab12Cd"));
    }

    static synchronized DataSource get() throws IOException {
        if (shared != null) return shared;
        boolean docker;
        try {
            docker = DockerClientFactory.instance().isDockerAvailable();
        } catch (Throwable t) {
            docker = false;
        }
        if (docker) {
            PostgreSQLContainer<?> pg = new PostgreSQLContainer<>("postgres:16-alpine");
            pg.start();
            shared = DataSourceBuilder.create().url(pg.getJdbcUrl()).username(pg.getUsername()).password(pg.getPassword()).build();
        } else {
            shared = EmbeddedPostgres.start().getPostgresDatabase();
        }
        return shared;
    }
}
