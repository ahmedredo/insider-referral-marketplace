package com.insider.referral.taxonomy;

import java.util.List;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;

import com.insider.referral.common.AuditService;
import com.insider.referral.security.AuthPrincipal;
import com.insider.referral.taxonomy.SkillService.*;

/** The shared skill list: suggestions and checks while typing (public), and the admin's review and editing. */
@RestController
@RequestMapping("/api/v1")
public class SkillController {
    public record CreateSkill(String name, Skill.Type type) {}
    public record UpdateSkill(String name, Skill.Type type) {}
    public record MergeBody(Long intoId) {}
    public record AliasBody(String alias) {}
    public record RelationBody(SkillRelation.Type type, Long otherId) {}
    public record WeightBody(Integer weight) {}

    private final SkillService skills;
    private final AuditService audit;

    public SkillController(SkillService skills, AuditService audit) {
        this.skills = skills;
        this.audit = audit;
    }

    /** While typing; with nothing typed and a specialization, the skills typical for that kind of job. */
    @GetMapping("/skills")
    public List<SkillDto> suggest(@RequestParam(required = false) String q, @RequestParam(required = false) String specialization) {
        return skills.suggest(q, specialization);
    }

    /** Before adding a skill that wasn't picked: the same skill under another spelling, close ones, or a job title. */
    @GetMapping("/skills/check")
    public CheckResult check(@RequestParam String name) {
        return skills.check(name);
    }

    @GetMapping("/skills/graph")
    public SkillGraph graph(@RequestParam String name) {
        return skills.graph(name);
    }

    // ---- admin (under /api/v1/admin: ADMIN only) ----

    @GetMapping("/admin/skills")
    public List<AdminSkillDto> list(@RequestParam(required = false) Skill.Status status, @RequestParam(required = false) String q) {
        return skills.adminList(status, q);
    }

    @GetMapping("/admin/skills/{id}")
    public AdminSkillDetail detail(@PathVariable Long id) {
        return skills.adminDetail(id);
    }

    @PostMapping("/admin/skills")
    @ResponseStatus(HttpStatus.CREATED)
    public AdminSkillDetail create(@AuthenticationPrincipal AuthPrincipal me, @RequestBody CreateSkill body) {
        AdminSkillDetail d = skills.create(body.name(), body.type());
        log(me, "SKILL_CREATE", d.skill().id(), Map.of("name", d.skill().name()));
        return d;
    }

    @PutMapping("/admin/skills/{id}")
    public AdminSkillDetail update(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody UpdateSkill body) {
        AdminSkillDetail d = skills.update(id, body.name(), body.type());
        log(me, "SKILL_UPDATE", id, Map.of("name", d.skill().name(), "type", d.skill().type().name()));
        return d;
    }

    @PostMapping("/admin/skills/{id}/approve")
    public AdminSkillDetail approve(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        AdminSkillDetail d = skills.approve(id);
        log(me, "SKILL_APPROVE", id, Map.of("name", d.skill().name()));
        return d;
    }

    /** Returns the skill it was merged into. */
    @PostMapping("/admin/skills/{id}/merge")
    public AdminSkillDetail merge(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody MergeBody body) {
        AdminSkillDetail d = skills.merge(id, body.intoId());
        log(me, "SKILL_MERGE", id, Map.of("into", d.skill().name()));
        return d;
    }

    @DeleteMapping("/admin/skills/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id) {
        skills.delete(id);
        log(me, "SKILL_DELETE", id, Map.of());
    }

    @PostMapping("/admin/skills/{id}/aliases")
    public AdminSkillDetail addAlias(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody AliasBody body) {
        log(me, "SKILL_ALIAS_ADD", id, Map.of("alias", String.valueOf(body.alias())));
        return skills.addAlias(id, body.alias());
    }

    @DeleteMapping("/admin/skills/{id}/aliases")
    public AdminSkillDetail removeAlias(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestParam String alias) {
        log(me, "SKILL_ALIAS_REMOVE", id, Map.of("alias", alias));
        return skills.removeAlias(id, alias);
    }

    @PostMapping("/admin/skills/{id}/relations")
    public AdminSkillDetail addRelation(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @RequestBody RelationBody body) {
        AdminSkillDetail d = skills.addRelation(id, body.type(), body.otherId());
        log(me, "SKILL_RELATION_ADD", id, Map.of("type", String.valueOf(body.type()), "other", String.valueOf(body.otherId())));
        return d;
    }

    @DeleteMapping("/admin/skills/{id}/relations")
    public AdminSkillDetail removeRelation(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id,
                                           @RequestParam SkillRelation.Type type, @RequestParam Long otherId) {
        log(me, "SKILL_RELATION_REMOVE", id, Map.of("type", type.name(), "other", String.valueOf(otherId)));
        return skills.removeRelation(id, type, otherId);
    }

    @PutMapping("/admin/skills/{id}/specializations/{code}")
    public AdminSkillDetail link(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @PathVariable String code,
                                 @RequestBody WeightBody body) {
        AdminSkillDetail d = skills.link(id, code, body.weight() == null ? 5 : body.weight());
        log(me, "SKILL_LINK", id, Map.of("specialization", code, "weight", String.valueOf(body.weight())));
        return d;
    }

    @DeleteMapping("/admin/skills/{id}/specializations/{code}")
    public AdminSkillDetail unlink(@AuthenticationPrincipal AuthPrincipal me, @PathVariable Long id, @PathVariable String code) {
        log(me, "SKILL_UNLINK", id, Map.of("specialization", code));
        return skills.unlink(id, code);
    }

    private void log(AuthPrincipal me, String action, Long id, Map<String, ?> data) {
        audit.log(me.id(), action, "skill", id, data);
    }
}
