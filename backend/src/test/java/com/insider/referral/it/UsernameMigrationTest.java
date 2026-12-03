package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.LinkedHashMap;
import java.util.Map;

import javax.sql.DataSource;

import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;

/**
 * V23 gives every existing account a username derived from its email, unique, and makes email optional.
 * Runs the real migrations in a throw-away schema: up to V22 (everything before it), add accounts, then V23+.
 */
class UsernameMigrationTest {

    @Test
    void existingAccountsGetUniqueUsernamesFromTheirEmail() throws Exception {
        DataSource ds = TestDatabase.get();
        String schema = "v23_check_" + System.nanoTime();
        Flyway.configure().dataSource(ds).schemas(schema).locations("classpath:db/migration").target("22").load().migrate();

        Map<String, String> expected = new LinkedHashMap<>();
        expected.put("sara.ali@x.com", "sara.ali");
        expected.put("Sara.Ali@y.com", "sara.ali2");        // same base: numbered
        expected.put("a@x.com", "auser");                   // too short: padded
        expected.put("weird+tag-name@x.com", "weirdtagname"); // characters a username can't have are dropped
        expected.put("sara.ali2@z.com", "sara.ali22");      // its natural name was already given out above
        expected.put("admin@local.test", "admin");

        try (Connection c = ds.getConnection()) {
            int n = 0;
            for (String email : expected.keySet()) {
                try (PreparedStatement st = c.prepareStatement("insert into " + schema
                        + ".users (role, email, password_hash, linkedin_url) values (?, ?, 'x', ?)")) {
                    st.setString(1, email.startsWith("admin") ? "ADMIN" : "CANDIDATE");
                    st.setString(2, email);
                    st.setString(3, "linkedin.com/in/migration-" + (++n));
                    st.executeUpdate();
                }
            }
        }

        Flyway.configure().dataSource(ds).schemas(schema).locations("classpath:db/migration").load().migrate();

        try (Connection c = ds.getConnection()) {
            for (var e : expected.entrySet()) {
                try (PreparedStatement st = c.prepareStatement("select username from " + schema + ".users where email = ?")) {
                    st.setString(1, e.getKey());
                    try (ResultSet rs = st.executeQuery()) {
                        assertThat(rs.next()).isTrue();
                        assertThat(rs.getString(1)).as(e.getKey()).isEqualTo(e.getValue());
                    }
                }
            }
            // new username accounts have no email; usernames stay unique
            try (PreparedStatement st = c.prepareStatement("insert into " + schema
                    + ".users (role, username, password_hash) values ('CANDIDATE', 'fresh.user', 'x')")) {
                assertThat(st.executeUpdate()).isEqualTo(1);
            }
            assertThatThrownBy(() -> {
                try (PreparedStatement st = c.prepareStatement("insert into " + schema
                        + ".users (role, username, password_hash) values ('CANDIDATE', 'fresh.user', 'x')")) {
                    st.executeUpdate();
                }
            }).isInstanceOf(SQLException.class);
            try (var st = c.createStatement()) {
                st.execute("drop schema " + schema + " cascade");
            }
        }
    }
}
