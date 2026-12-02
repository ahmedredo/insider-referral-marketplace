package com.insider.referral.taxonomy;

import java.text.Normalizer;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.*;
import java.util.function.Function;
import java.util.stream.Collectors;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.insider.referral.common.ApiException;

/**
 * The job taxonomy (docs/job-taxonomy.md): profession = field → specialization, the employer's industry, and free
 * skills (see {@link SkillService}). The fields, specializations and industries are few and read on every list, so they're cached in memory
 * (reloaded after an admin change, and every few minutes so other servers see it too).
 */
@Service
public class TaxonomyService {
    /** Generic levels, valid for any profession. */
    public static final List<String> SENIORITIES = List.of("INTERN", "JUNIOR", "MID", "SENIOR", "LEAD", "MANAGER", "DIRECTOR", "EXECUTIVE");

    /** A code with its display name, e.g. ("mechanical-engineering", "Mechanical Engineering"). */
    public record Label(String code, String name) {}
    public record SpecializationDto(String code, String name, boolean active) {}
    public record FieldDto(String code, String name, boolean active, List<SpecializationDto> specializations) {}
    public record IndustryDto(String code, String name, boolean active) {}
    public record TaxonomyDto(List<FieldDto> fields, List<IndustryDto> industries, List<String> seniorities) {}
    /** A specialization with its field, resolved from a code. */
    public record Profession(JobField field, JobSpecialization specialization) {}

    private record Snapshot(Map<Long, JobField> fields, Map<String, JobField> fieldsByCode,
                            Map<Long, JobSpecialization> specs, Map<String, JobSpecialization> specsByCode,
                            Map<Long, Industry> industries, Map<String, Industry> industriesByCode, Instant loadedAt) {}

    private static final Duration RELOAD = Duration.ofMinutes(5);

    private final JobFieldRepository fieldRepo;
    private final JobSpecializationRepository specRepo;
    private final IndustryRepository industryRepo;
    private final Clock clock;
    private volatile Snapshot cache;

    public TaxonomyService(JobFieldRepository fieldRepo, JobSpecializationRepository specRepo, IndustryRepository industryRepo,
                           Clock clock) {
        this.fieldRepo = fieldRepo;
        this.specRepo = specRepo;
        this.industryRepo = industryRepo;
        this.clock = clock;
    }

    // ------------------------------------------------------------------ reads

    /** Everything for pickers; {@code includeHidden} for the admin page. */
    public TaxonomyDto taxonomy(boolean includeHidden) {
        Snapshot s = snapshot();
        Map<Long, List<JobSpecialization>> byField = s.specs().values().stream()
                .filter(x -> includeHidden || x.isActive())
                .collect(Collectors.groupingBy(JobSpecialization::getFieldId));
        List<FieldDto> fields = s.fields().values().stream()
                .filter(f -> includeHidden || f.isActive())
                .sorted(Comparator.comparingInt(JobField::getSort).thenComparing(JobField::getName))
                .map(f -> new FieldDto(f.getCode(), f.getName(), f.isActive(), byField.getOrDefault(f.getId(), List.of()).stream()
                        .sorted(Comparator.comparingInt(JobSpecialization::getSort).thenComparing(JobSpecialization::getName))
                        .map(x -> new SpecializationDto(x.getCode(), x.getName(), x.isActive())).toList()))
                .toList();
        List<IndustryDto> industries = s.industries().values().stream()
                .filter(i -> includeHidden || i.isActive())
                .sorted(Comparator.comparingInt(Industry::getSort).thenComparing(Industry::getName))
                .map(i -> new IndustryDto(i.getCode(), i.getName(), i.isActive())).toList();
        return new TaxonomyDto(fields, industries, SENIORITIES);
    }

    /** For posting and alerts: an active specialization (and its field). */
    public Profession profession(String specializationCode) {
        JobSpecialization sp = specializationCode == null ? null : snapshot().specsByCode().get(specializationCode.trim());
        if (sp == null || !sp.isActive()) throw ApiException.badRequest("INVALID_SPECIALIZATION", "Choose a profession from the list");
        return new Profession(snapshot().fields().get(sp.getFieldId()), sp);
    }

    /** null for blank; 400 for an unknown code. Hidden entries are still accepted (old links, filters). */
    public Long fieldId(String code) { return lookup(code, snapshot().fieldsByCode(), JobField::getId, "INVALID_FIELD"); }
    public Long specializationId(String code) { return lookup(code, snapshot().specsByCode(), JobSpecialization::getId, "INVALID_SPECIALIZATION"); }
    public Long industryId(String code) { return lookup(code, snapshot().industriesByCode(), Industry::getId, "INVALID_INDUSTRY"); }

    public Long fieldOfSpecialization(Long specializationId) {
        JobSpecialization sp = snapshot().specs().get(specializationId);
        return sp == null ? null : sp.getFieldId();
    }

    public Label field(Long id) { JobField f = id == null ? null : snapshot().fields().get(id); return f == null ? null : new Label(f.getCode(), f.getName()); }
    public Label specialization(Long id) { JobSpecialization x = id == null ? null : snapshot().specs().get(id); return x == null ? null : new Label(x.getCode(), x.getName()); }
    public Label industry(Long id) { Industry i = id == null ? null : snapshot().industries().get(id); return i == null ? null : new Label(i.getCode(), i.getName()); }

    // ------------------------------------------------------------------ admin

    @Transactional
    public FieldDto addField(String name) {
        String n = cleanName(name);
        if (fieldRepo.existsByNameIgnoreCase(n)) throw ApiException.conflict("NAME_EXISTS", "There is already a field with this name");
        JobField f = new JobField();
        f.setName(n);
        f.setCode(uniqueCode(n, fieldRepo::existsByCode));
        f.setSort(snapshot().fields().values().stream().mapToInt(JobField::getSort).max().orElse(0) + 10);
        fieldRepo.save(f);
        // every field has an "Other" so a job always has a home
        JobSpecialization other = new JobSpecialization();
        other.setFieldId(f.getId());
        other.setName("Other " + n);
        other.setCode(uniqueCode("other " + n, specRepo::existsByCode));
        other.setSort(999);
        specRepo.save(other);
        reload();
        return taxonomy(true).fields().stream().filter(x -> x.code().equals(f.getCode())).findFirst().orElseThrow();
    }

    @Transactional
    public void updateField(String code, String name, Boolean active) {
        JobField f = Optional.ofNullable(snapshot().fieldsByCode().get(code)).flatMap(x -> fieldRepo.findById(x.getId()))
                .orElseThrow(() -> ApiException.notFound("Field"));
        if (name != null) {
            String n = cleanName(name);
            if (!n.equalsIgnoreCase(f.getName()) && fieldRepo.existsByNameIgnoreCase(n)) {
                throw ApiException.conflict("NAME_EXISTS", "There is already a field with this name");
            }
            f.setName(n);
        }
        if (active != null) f.setActive(active);
        reload();
    }

    @Transactional
    public SpecializationDto addSpecialization(String fieldCode, String name) {
        JobField f = Optional.ofNullable(snapshot().fieldsByCode().get(fieldCode)).orElseThrow(() -> ApiException.notFound("Field"));
        String n = cleanName(name);
        if (specRepo.existsByFieldIdAndNameIgnoreCase(f.getId(), n)) {
            throw ApiException.conflict("NAME_EXISTS", "This field already has a specialization with this name");
        }
        JobSpecialization s = new JobSpecialization();
        s.setFieldId(f.getId());
        s.setName(n);
        s.setCode(uniqueCode(n, specRepo::existsByCode));
        s.setSort(snapshot().specs().values().stream().filter(x -> x.getFieldId().equals(f.getId()) && x.getSort() < 999)
                .mapToInt(JobSpecialization::getSort).max().orElse(0) + 10);
        specRepo.save(s);
        reload();
        return new SpecializationDto(s.getCode(), s.getName(), true);
    }

    @Transactional
    public void updateSpecialization(String code, String name, Boolean active) {
        JobSpecialization s = Optional.ofNullable(snapshot().specsByCode().get(code)).flatMap(x -> specRepo.findById(x.getId()))
                .orElseThrow(() -> ApiException.notFound("Specialization"));
        if (name != null) {
            String n = cleanName(name);
            if (!n.equalsIgnoreCase(s.getName()) && specRepo.existsByFieldIdAndNameIgnoreCase(s.getFieldId(), n)) {
                throw ApiException.conflict("NAME_EXISTS", "This field already has a specialization with this name");
            }
            s.setName(n);
        }
        if (active != null) s.setActive(active);
        reload();
    }

    @Transactional
    public IndustryDto addIndustry(String name) {
        String n = cleanName(name);
        if (industryRepo.existsByNameIgnoreCase(n)) throw ApiException.conflict("NAME_EXISTS", "There is already an industry with this name");
        Industry i = new Industry();
        i.setName(n);
        i.setCode(uniqueCode(n, industryRepo::existsByCode));
        i.setSort(snapshot().industries().values().stream().filter(x -> x.getSort() < 999).mapToInt(Industry::getSort).max().orElse(0) + 10);
        industryRepo.save(i);
        reload();
        return new IndustryDto(i.getCode(), i.getName(), true);
    }

    @Transactional
    public void updateIndustry(String code, String name, Boolean active) {
        Industry i = Optional.ofNullable(snapshot().industriesByCode().get(code)).flatMap(x -> industryRepo.findById(x.getId()))
                .orElseThrow(() -> ApiException.notFound("Industry"));
        if (name != null) {
            String n = cleanName(name);
            if (!n.equalsIgnoreCase(i.getName()) && industryRepo.existsByNameIgnoreCase(n)) {
                throw ApiException.conflict("NAME_EXISTS", "There is already an industry with this name");
            }
            i.setName(n);
        }
        if (active != null) i.setActive(active);
        reload();
    }

    // ------------------------------------------------------------------ helpers

    private static String cleanName(String name) {
        String n = name == null ? "" : name.trim().replaceAll("\\s+", " ");
        if (n.length() < 2 || n.length() > 120) throw ApiException.badRequest("INVALID_NAME", "Use 2 to 120 characters");
        return n;
    }

    /** "Petroleum Engineering" -> "petroleum-engineering" (or "-2", "-3" if taken). */
    static String slug(String name) {
        String s = Normalizer.normalize(name, Normalizer.Form.NFKD).replaceAll("\\p{M}", "").toLowerCase(Locale.ROOT)
                .replace("&", " and ").replaceAll("[^a-z0-9]+", "-").replaceAll("^-|-$", "");
        return s.isEmpty() ? "item" : s.length() > 70 ? s.substring(0, 70) : s;
    }

    private static String uniqueCode(String name, java.util.function.Predicate<String> taken) {
        String base = slug(name), code = base;
        for (int i = 2; taken.test(code); i++) code = base + "-" + i;
        return code;
    }

    private static <T> Long lookup(String code, Map<String, T> byCode, Function<T, Long> id, String error) {
        if (code == null || code.isBlank()) return null;
        T x = byCode.get(code.trim());
        if (x == null) throw ApiException.badRequest(error, "Unknown category " + code);
        return id.apply(x);
    }

    private Snapshot snapshot() {
        Snapshot s = cache;
        if (s == null || s.loadedAt().plus(RELOAD).isBefore(Instant.now(clock))) s = reload();
        return s;
    }

    private synchronized Snapshot reload() {
        List<JobField> fields = fieldRepo.findAll();
        List<JobSpecialization> specs = specRepo.findAll();
        List<Industry> industries = industryRepo.findAll();
        // copies: the cache must not hold entities a transaction is still changing
        Snapshot s = new Snapshot(
                fields.stream().collect(Collectors.toMap(JobField::getId, TaxonomyService::copy)),
                fields.stream().collect(Collectors.toMap(JobField::getCode, TaxonomyService::copy)),
                specs.stream().collect(Collectors.toMap(JobSpecialization::getId, TaxonomyService::copy)),
                specs.stream().collect(Collectors.toMap(JobSpecialization::getCode, TaxonomyService::copy)),
                industries.stream().collect(Collectors.toMap(Industry::getId, TaxonomyService::copy)),
                industries.stream().collect(Collectors.toMap(Industry::getCode, TaxonomyService::copy)),
                Instant.now(clock));
        cache = s;
        return s;
    }

    private static JobField copy(JobField f) {
        JobField c = new JobField(); c.setId(f.getId()); c.setCode(f.getCode()); c.setName(f.getName()); c.setSort(f.getSort()); c.setActive(f.isActive());
        return c;
    }

    private static JobSpecialization copy(JobSpecialization f) {
        JobSpecialization c = new JobSpecialization(); c.setId(f.getId()); c.setFieldId(f.getFieldId()); c.setCode(f.getCode());
        c.setName(f.getName()); c.setSort(f.getSort()); c.setActive(f.isActive());
        return c;
    }

    private static Industry copy(Industry f) {
        Industry c = new Industry(); c.setId(f.getId()); c.setCode(f.getCode()); c.setName(f.getName()); c.setSort(f.getSort()); c.setActive(f.isActive());
        return c;
    }
}
