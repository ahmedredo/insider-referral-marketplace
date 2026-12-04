package com.insider.referral.category;

import java.util.LinkedHashSet;
import java.util.List;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;
import com.insider.referral.taxonomy.TaxonomyService;

/**
 * The main job categories (fields such as "Software & IT" or "Design & Creative") a person works in. Picked at
 * sign-up and in the profile; the jobs list starts filtered to them. Only whole fields, never specializations.
 */
@Service
public class CategoryService {
    public static final int MAX = 5;

    private final JdbcTemplate jdbc;
    private final TaxonomyService taxonomy;

    public CategoryService(JdbcTemplate jdbc, TaxonomyService taxonomy) {
        this.jdbc = jdbc;
        this.taxonomy = taxonomy;
    }

    /** Field codes, in the taxonomy's order. Hidden fields are left out. */
    public List<String> codes(Long userId) {
        return jdbc.queryForList("""
                select f.code from user_categories uc join job_fields f on f.id = uc.field_id
                where uc.user_id = ? and f.active order by f.sort, f.name
                """, String.class, userId);
    }

    @Transactional
    public List<String> replace(Long userId, List<String> codes) {
        LinkedHashSet<Long> ids = new LinkedHashSet<>();
        for (String c : codes == null ? List.<String>of() : codes) {
            if (c == null || c.isBlank()) continue;
            Long id = taxonomy.fieldId(c.trim());   // unknown code -> 400 INVALID_FIELD
            if (id != null) ids.add(id);
        }
        if (ids.size() > MAX) throw ApiException.badRequest("TOO_MANY_CATEGORIES", "Pick up to " + MAX + " categories");
        jdbc.update("delete from user_categories where user_id = ?", userId);
        for (Long id : ids) jdbc.update("insert into user_categories (user_id, field_id) values (?, ?)", userId, id);
        return codes(userId);
    }
}
