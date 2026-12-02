package com.insider.referral.taxonomy;

import java.time.Duration;
import java.util.List;
import java.util.Map;

import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.common.AuditService;
import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.taxonomy.TaxonomyService.*;

/** Job categories for pickers and filters (public), and the admin's editing endpoints. Skills: {@link SkillController}. */
@RestController
@RequestMapping("/api/v1")
public class TaxonomyController {
    public record NameBody(String name) {}
    public record UpdateBody(String name, Boolean active) {}

    private final TaxonomyService taxonomy;
    private final AuditService audit;

    public TaxonomyController(TaxonomyService taxonomy, AuditService audit) {
        this.taxonomy = taxonomy;
        this.audit = audit;
    }

    /** Fields with their specializations, industries and levels. Changes rarely: browsers may keep it 10 minutes. */
    @GetMapping("/taxonomy")
    public ResponseEntity<TaxonomyDto> get() {
        return ResponseEntity.ok().cacheControl(CacheControl.maxAge(Duration.ofMinutes(10)).cachePublic()).body(taxonomy.taxonomy(false));
    }

    // ---- admin (under /api/v1/admin: ADMIN only) ----

    @GetMapping("/admin/taxonomy")
    public TaxonomyDto adminGet() {
        return taxonomy.taxonomy(true);
    }

    @PostMapping("/admin/taxonomy/fields")
    @ResponseStatus(HttpStatus.CREATED)
    public FieldDto addField(@AuthenticationPrincipal AuthPrincipal me, @RequestBody NameBody body) {
        FieldDto f = taxonomy.addField(body.name());
        audit.log(me.id(), "TAXONOMY_ADD_FIELD", "job_field", null, Map.of("code", f.code(), "name", f.name()));
        return f;
    }

    @PutMapping("/admin/taxonomy/fields/{code}")
    public TaxonomyDto updateField(@AuthenticationPrincipal AuthPrincipal me, @PathVariable String code, @RequestBody UpdateBody body) {
        taxonomy.updateField(code, body.name(), body.active());
        audit.log(me.id(), "TAXONOMY_UPDATE_FIELD", "job_field", null, change(code, body));
        return taxonomy.taxonomy(true);
    }

    @PostMapping("/admin/taxonomy/fields/{code}/specializations")
    @ResponseStatus(HttpStatus.CREATED)
    public SpecializationDto addSpecialization(@AuthenticationPrincipal AuthPrincipal me, @PathVariable String code, @RequestBody NameBody body) {
        SpecializationDto s = taxonomy.addSpecialization(code, body.name());
        audit.log(me.id(), "TAXONOMY_ADD_SPECIALIZATION", "job_specialization", null, Map.of("field", code, "code", s.code(), "name", s.name()));
        return s;
    }

    @PutMapping("/admin/taxonomy/specializations/{code}")
    public TaxonomyDto updateSpecialization(@AuthenticationPrincipal AuthPrincipal me, @PathVariable String code, @RequestBody UpdateBody body) {
        taxonomy.updateSpecialization(code, body.name(), body.active());
        audit.log(me.id(), "TAXONOMY_UPDATE_SPECIALIZATION", "job_specialization", null, change(code, body));
        return taxonomy.taxonomy(true);
    }

    @PostMapping("/admin/taxonomy/industries")
    @ResponseStatus(HttpStatus.CREATED)
    public IndustryDto addIndustry(@AuthenticationPrincipal AuthPrincipal me, @RequestBody NameBody body) {
        IndustryDto i = taxonomy.addIndustry(body.name());
        audit.log(me.id(), "TAXONOMY_ADD_INDUSTRY", "industry", null, Map.of("code", i.code(), "name", i.name()));
        return i;
    }

    @PutMapping("/admin/taxonomy/industries/{code}")
    public TaxonomyDto updateIndustry(@AuthenticationPrincipal AuthPrincipal me, @PathVariable String code, @RequestBody UpdateBody body) {
        taxonomy.updateIndustry(code, body.name(), body.active());
        audit.log(me.id(), "TAXONOMY_UPDATE_INDUSTRY", "industry", null, change(code, body));
        return taxonomy.taxonomy(true);
    }

    private static Map<String, Object> change(String code, UpdateBody b) {
        Map<String, Object> m = new java.util.HashMap<>();
        m.put("code", code);
        if (b.name() != null) m.put("name", b.name());
        if (b.active() != null) m.put("active", b.active());
        return m;
    }
}
