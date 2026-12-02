package com.insider.referral.it;

import static org.assertj.core.api.Assertions.assertThat;

import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.Statement;
import java.util.HashMap;
import java.util.Map;

import javax.sql.DataSource;

import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;

/**
 * V18 replaced the tech-only role_category with field → specialization. Existing jobs and job alerts must keep
 * their meaning: run the migrations to V17 in a separate schema, add old-style rows, then run V18.
 */
class TaxonomyMigrationTest {

    /** V19: skills typed before the shared list are matched to it; spellings of a curated skill are merged into it. */
    @Test
    void earlierSkillsJoinTheSharedList() throws Exception {
        DataSource ds = TestDatabase.get();
        String schema = "mig_v19_" + System.nanoTime();
        Flyway.configure().dataSource(ds).schemas(schema).target("18").load().migrate();
        try (Connection c = ds.getConnection(); Statement st = c.createStatement()) {
            st.execute("set search_path to " + schema);
            st.execute("insert into users (id, role, email, linkedin_url, created_at) values (1, 'REFERRER', 'r@m.test', 'linkedin.com/in/r', now())");
            st.execute("insert into companies (id, name, name_key) values (1, 'Old Co', 'old co')");
            st.execute("""
                    insert into opportunities (id, company_id, created_by, title, field_id, specialization_id)
                    select 1, 1, 1, 'Old job', s.field_id, s.id from job_specializations s where s.code = 'backend-development'""");
            st.execute("insert into skills (key, name) values ('springboot', 'Springboot'), ('autocad', 'autocad'), ('quarkus', 'Quarkus')");
            st.execute("insert into opportunity_skills select 1, id from skills");
        }
        Flyway.configure().dataSource(ds).schemas(schema).load().migrate();
        try (Connection c = ds.getConnection(); Statement st = c.createStatement()) {
            st.execute("set search_path to " + schema);
            Map<String, String> onJob = new HashMap<>();
            try (ResultSet r = st.executeQuery("select s.name, s.status from opportunity_skills os join skills s on s.id = os.skill_id where os.opportunity_id = 1")) {
                while (r.next()) onJob.put(r.getString(1), r.getString(2));
            }
            assertThat(onJob).containsOnlyKeys("Spring Boot", "AutoCAD", "Quarkus");                 // curated names win
            try (ResultSet r = st.executeQuery("select status, (select name from skills t where t.id = s.merged_into_id) from skills s where key = 'springboot'")) {
                r.next();
                assertThat(r.getString(1)).isEqualTo("MERGED");
                assertThat(r.getString(2)).isEqualTo("Spring Boot");
            }
            try (ResultSet r = st.executeQuery("select s.name from skill_aliases a join skills s on s.id = a.skill_id where a.alias_key = 'quarkus'")) {
                assertThat(r.next()).isTrue();                                                       // earlier skills are findable
                assertThat(r.getString(1)).isEqualTo("Quarkus");
            }
        }
    }

    @Test
    void oldCategoriesMapOntoTheNewProfessions() throws Exception {
        DataSource ds = TestDatabase.get();
        String schema = "mig_v18_" + System.nanoTime();
        Flyway.configure().dataSource(ds).schemas(schema).target("17").load().migrate();

        try (Connection c = ds.getConnection(); Statement st = c.createStatement()) {
            st.execute("set search_path to " + schema);
            st.execute("insert into users (id, role, email, linkedin_url, created_at) values (1, 'CANDIDATE', 'a@m.test', 'linkedin.com/in/a', now())");
            st.execute("insert into companies (id, name, name_key) values (1, 'Old Co', 'old co')");
            String[] roles = {"BACKEND", "DEVOPS", "DATA", "MARKETING", "HR", "OTHER", "SOMETHING_ODD"};
            for (int i = 0; i < roles.length; i++) {
                st.execute("insert into opportunities (id, company_id, created_by, title, role_category) values ("
                        + (i + 1) + ", 1, 1, 'Job " + i + "', '" + roles[i] + "')");
            }
            st.execute("insert into candidate_interests (id, user_id, role_category) values (1, 1, 'BACKEND'), (2, 1, 'DATA'), (3, 1, 'FINANCE')");
        }

        Flyway.configure().dataSource(ds).schemas(schema).load().migrate();

        try (Connection c = ds.getConnection(); Statement st = c.createStatement()) {
            st.execute("set search_path to " + schema);
            Map<String, String> jobs = new HashMap<>();
            try (ResultSet r = st.executeQuery("""
                    select o.title, f.code || '/' || s.code from opportunities o
                    join job_specializations s on s.id = o.specialization_id join job_fields f on f.id = o.field_id""")) {
                while (r.next()) jobs.put(r.getString(1), r.getString(2));
            }
            assertThat(jobs).containsEntry("Job 0", "software-and-it/backend-development")
                    .containsEntry("Job 1", "software-and-it/devops-and-cloud")
                    .containsEntry("Job 2", "data-and-ai/data-analysis")
                    .containsEntry("Job 3", "marketing-and-communications/other-marketing-and-communications")
                    .containsEntry("Job 4", "human-resources/other-human-resources")
                    .containsEntry("Job 5", "other/other")
                    .containsEntry("Job 6", "other/other");                                    // unknown values still get a home

            Map<Long, String> alerts = new HashMap<>();
            try (ResultSet r = st.executeQuery("""
                    select i.id, coalesce(f.code, '-') || '/' || coalesce(s.code, '-') from candidate_interests i
                    left join job_fields f on f.id = i.field_id left join job_specializations s on s.id = i.specialization_id""")) {
                while (r.next()) alerts.put(r.getLong(1), r.getString(2));
            }
            assertThat(alerts).containsEntry(1L, "software-and-it/backend-development")      // a tech sub-role: that specialization
                    .containsEntry(2L, "data-and-ai/-")                                          // a broad one: the whole field
                    .containsEntry(3L, "finance-and-accounting/-");
            try (ResultSet r = st.executeQuery("select count(*) from information_schema.columns where table_schema = '" + schema
                    + "' and column_name = 'role_category'")) {
                r.next();
                assertThat(r.getInt(1)).isZero();
            }
        }
    }
}
