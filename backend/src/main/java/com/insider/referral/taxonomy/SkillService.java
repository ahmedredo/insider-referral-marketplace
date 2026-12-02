package com.insider.referral.taxonomy;

import java.text.Normalizer;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.*;
import java.util.stream.Collectors;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import com.insider.referral.common.ApiException;
import com.insider.referral.notification.NotificationService;
import com.insider.referral.notification.NotificationType;

/**
 * The shared skill list (docs/job-taxonomy.md, "Skills").
 * <ul>
 *   <li><b>One skill, many spellings:</b> aliases are squeezed to letters/digits/+#& ("Spring-Boot", "springboot",
 *       "Spring Boot" → one key), so typing any of them picks the same skill.</li>
 *   <li><b>Did you mean:</b> close spellings are offered (edit distance), never merged automatically
 *       (Java ≠ JavaScript, C ≠ C#).</li>
 *   <li><b>New skills</b> work right away on the job that uses them but wait for review (PENDING) before others see
 *       them; three different people using one approves it.</li>
 *   <li><b>Relations:</b> a search for a broader skill (Spring Framework) also finds the narrower ones (Spring Boot);
 *       related skills (Hibernate) are only suggested.</li>
 * </ul>
 * Everything is read from an in-memory index rebuilt after each change (and every few minutes, for other servers).
 */
@Service
public class SkillService {
    public static final int MAX_PER_JOB = 15;
    /** Distinct people whose jobs use a pending skill before it's approved without review. */
    static final int AUTO_APPROVE_USERS = 3;
    private static final Duration RELOAD = Duration.ofMinutes(5);
    /** "Java Developer" is a job title, not a skill. */
    private static final Set<String> TITLE_WORDS = Set.of("developer", "developers", "engineer", "engineers", "manager",
            "specialist", "analyst", "consultant", "officer", "designer", "architect", "administrator", "technician",
            "intern", "lead", "director", "coordinator", "executive", "assistant", "programmer", "expert", "head");

    public record SkillDto(String name, Skill.Type type, Skill.Status status, String matchedAlias) {}
    /** match: the same skill (any spelling); didYouMean: close spellings; titleHint: the skill inside a job title. */
    public record CheckResult(SkillDto match, List<SkillDto> didYouMean, boolean looksLikeTitle, SkillDto titleHint) {}
    public record SkillGraph(SkillDto skill, List<SkillDto> broader, List<SkillDto> narrower, List<SkillDto> related) {}
    public record Ref(Long id, String name) {}
    public record AdminSkillDto(Long id, String name, Skill.Type type, Skill.Status status, long jobs, long posters,
                                List<String> aliases, Instant createdAt) {}
    public record SpecLink(String code, String name, int weight) {}
    public record AdminSkillDetail(AdminSkillDto skill, List<Ref> broader, List<Ref> narrower, List<Ref> related,
                                   List<SpecLink> specializations, String mergedInto) {}

    private record Entry(long id, String name, Skill.Type type, Skill.Status status, Long mergedInto, Instant createdAt) {}
    private record Index(Map<Long, Entry> byId, Map<String, Long> aliasToId, Map<Long, List<String[]>> aliasesOf,
                         Map<Long, Set<Long>> broader, Map<Long, Set<Long>> narrower, Map<Long, Set<Long>> related,
                         Map<Long, Map<Long, Integer>> bySpecialization, Map<Long, long[]> usage, Instant loadedAt) {}

    private final SkillRepository skills;
    private final SkillAliasRepository aliases;
    private final SkillRelationRepository relations;
    private final SpecializationSkillRepository links;
    private final TaxonomyService taxonomy;
    private final NotificationService notifications;
    private final JdbcTemplate jdbc;
    private final Clock clock;
    private volatile Index index;

    public SkillService(SkillRepository skills, SkillAliasRepository aliases, SkillRelationRepository relations,
                        SpecializationSkillRepository links, TaxonomyService taxonomy, NotificationService notifications,
                        JdbcTemplate jdbc, Clock clock) {
        this.skills = skills;
        this.aliases = aliases;
        this.relations = relations;
        this.links = links;
        this.taxonomy = taxonomy;
        this.notifications = notifications;
        this.jdbc = jdbc;
        this.clock = clock;
    }

    // ================================================================== text

    /** Tidy what was typed: single spaces, and no trailing version ("Java 17", "Angular v19" → Java, Angular). */
    public static String clean(String raw) {
        if (raw == null) return "";
        String s = Normalizer.normalize(raw, Normalizer.Form.NFKC).trim().replaceAll("\\s+", " ");
        return s.replaceAll("(?i)\\s+v?\\d+(\\.\\d+)*$", "").trim();
    }

    /** Lower-case, single-spaced: the skill's own key. */
    public static String key(String s) { return clean(s).toLowerCase(Locale.ROOT); }

    /** Only letters, digits and + # &: "Spring-Boot", "spring boot" and "springboot" are one alias. */
    public static String compact(String s) {
        return Normalizer.normalize(s == null ? "" : s, Normalizer.Form.NFKC).toLowerCase(Locale.ROOT).replaceAll("[^\\p{L}\\p{N}+#&]", "");
    }

    private static boolean looksLikeTitle(String cleaned) {
        String[] w = cleaned.toLowerCase(Locale.ROOT).split(" ");
        return w.length >= 2 && TITLE_WORDS.contains(w[w.length - 1]);
    }

    // ================================================================== public reads

    /** Suggestions while typing: same or similar names and spellings, most typical for the specialization first. */
    public List<SkillDto> suggest(String q, String specializationCode) {
        Index ix = index();
        Long specId = specializationCode == null || specializationCode.isBlank() ? null : taxonomy.specializationId(specializationCode);
        Map<Long, Integer> weights = specId == null ? Map.of() : ix.bySpecialization().getOrDefault(specId, Map.of());
        String qk = key(q == null ? "" : q), qc = compact(qk);
        if (qc.isEmpty()) {
            // nothing typed yet: the skills typical for this kind of job
            return weights.entrySet().stream().sorted(Map.Entry.<Long, Integer>comparingByValue().reversed()
                            .thenComparing(e -> -usage(ix, e.getKey())))
                    .map(e -> ix.byId().get(e.getKey())).filter(e -> e != null && e.status() == Skill.Status.ACTIVE)
                    .limit(12).map(e -> dto(e, null)).toList();
        }
        Map<Long, Double> score = new HashMap<>();
        Map<Long, String> via = new HashMap<>();
        for (var a : ix.aliasToId().entrySet()) {
            Entry e = ix.byId().get(a.getValue());
            if (e == null || e.status() != Skill.Status.ACTIVE) continue;
            String ac = a.getKey();
            String aliasName = aliasName(ix, e.id(), ac);
            boolean own = compact(e.name()).equals(ac);
            double s;
            if (ac.equals(qc)) s = 100;
            else if (ac.startsWith(qc)) s = own ? 80 : 70;
            else if (wordStarts(aliasName, qk)) s = own ? 65 : 55;
            else if (qc.length() >= 3 && ac.contains(qc)) s = 30;
            else continue;
            s += weights.getOrDefault(e.id(), 0) * 2 + Math.log1p(usage(ix, e.id()));
            if (s > score.getOrDefault(e.id(), -1d)) {
                score.put(e.id(), s);
                via.put(e.id(), own ? null : aliasName);
            }
        }
        return score.entrySet().stream().sorted(Map.Entry.<Long, Double>comparingByValue().reversed()).limit(10)
                .map(x -> dto(ix.byId().get(x.getKey()), via.get(x.getKey()))).toList();
    }

    /** Before adding a skill that wasn't picked from the suggestions: is it one we have, or close to one? */
    public CheckResult check(String raw) {
        Index ix = index();
        String c = clean(raw);
        Entry exact = resolve(ix, c);
        if (exact != null) return new CheckResult(dto(exact, compact(exact.name()).equals(compact(c)) ? null : c), List.of(), false, null);
        boolean title = looksLikeTitle(c);
        SkillDto hint = null;
        if (title) {
            Entry inner = resolve(ix, c.substring(0, c.lastIndexOf(' ')));
            if (inner != null && inner.status() == Skill.Status.ACTIVE) hint = dto(inner, null);
        }
        return new CheckResult(null, didYouMean(ix, compact(c)), title, hint);
    }

    /** A skill with what it's part of, what's part of it, and what's often used with it. */
    public SkillGraph graph(String name) {
        Index ix = index();
        Entry e = resolve(ix, clean(name));
        if (e == null) throw ApiException.notFound("Skill");
        return new SkillGraph(dto(e, null), dtos(ix, ix.broader().get(e.id())), dtos(ix, ix.narrower().get(e.id())),
                dtos(ix, ix.related().get(e.id())));
    }

    // ================================================================== used by jobs, search and alerts

    /**
     * The skills of a new job: each name becomes the existing skill (any spelling), or a new PENDING one.
     * Job titles ("Java Developer") are refused: they belong in the title.
     */
    @Transactional
    public List<Skill> forJob(List<String> names, Long userId) {
        if (names == null || names.isEmpty()) return List.of();
        Index ix = index();
        LinkedHashMap<Long, Skill> out = new LinkedHashMap<>();
        List<Skill> created = new ArrayList<>();
        for (String raw : names) {
            String c = clean(raw);
            if (c.isEmpty()) continue;
            if (!c.matches("[\\p{L}\\p{N}.][\\p{L}\\p{N} .+#/&'()-]{0,39}")) {
                throw ApiException.badRequest("INVALID_SKILL", "Skills use letters, numbers and . + # / & - (up to 40): " + c);
            }
            Entry e = resolve(ix, c);
            if (e != null) {
                out.putIfAbsent(e.id(), skills.getReferenceById(e.id()));
                continue;
            }
            if (looksLikeTitle(c)) {
                throw ApiException.badRequest("LOOKS_LIKE_TITLE", "\"" + c + "\" looks like a job title. Put it in the title and add its skills instead");
            }
            Skill s = skills.findByKey(key(c)).orElse(null);
            if (s == null) {
                s = new Skill();
                s.setKey(key(c));
                s.setName(c);
                s.setStatus(Skill.Status.PENDING);
                s.setCreatedBy(userId);
                s.setCreatedAt(Instant.now(clock));
                skills.save(s);
                if (!aliases.existsById(compact(c))) aliases.save(alias(compact(c), s.getId(), c));
                created.add(s);
            }
            out.putIfAbsent(s.getId(), s);
        }
        if (out.size() > MAX_PER_JOB) throw ApiException.badRequest("TOO_MANY_SKILLS", "Up to " + MAX_PER_JOB + " skills");
        for (Skill s : created) {
            notifications.notifyAdmins(NotificationType.ADMIN_SKILL_TO_REVIEW, Map.of("name", s.getName(), "link", "/admin/skills"));
        }
        if (!created.isEmpty()) reloadAfterCommit();
        return new ArrayList<>(out.values());
    }

    /** After a job is saved: a pending skill used by enough different people is approved. */
    @Transactional
    public void afterJobSaved(Collection<Skill> used) {
        boolean changed = false;
        for (Skill ref : used) {
            Skill s = skills.findById(ref.getId()).orElse(null);
            if (s == null || s.getStatus() != Skill.Status.PENDING) continue;
            Long people = jdbc.queryForObject("""
                    select count(distinct o.created_by) from opportunity_skills os join opportunities o on o.id = os.opportunity_id
                    where os.skill_id = ?""", Long.class, s.getId());
            if (people != null && people >= AUTO_APPROVE_USERS) {
                s.setStatus(Skill.Status.ACTIVE);
                changed = true;
            }
        }
        if (changed) reloadAfterCommit();
    }

    /** The skill (any spelling) and everything narrower, for "skill = Spring" filters. Empty if unknown. */
    public Set<Long> withNarrower(String name) {
        Index ix = index();
        Entry e = name == null || name.isBlank() ? null : resolve(ix, clean(name));
        if (e == null) return Set.of();
        Set<Long> out = new LinkedHashSet<>();
        Deque<Long> todo = new ArrayDeque<>(List.of(e.id()));
        while (!todo.isEmpty()) {
            Long id = todo.pop();
            if (out.add(id)) todo.addAll(ix.narrower().getOrDefault(id, Set.of()));
        }
        return out;
    }

    // ================================================================== admin

    public List<AdminSkillDto> adminList(Skill.Status status, String q) {
        Index ix = index();
        String qc = compact(q == null ? "" : q);
        return ix.byId().values().stream()
                .filter(e -> status == null ? e.status() != Skill.Status.MERGED : e.status() == status)
                .filter(e -> qc.isEmpty() || ix.aliasesOf().getOrDefault(e.id(), List.of()).stream().anyMatch(a -> a[0].contains(qc)))
                .sorted(Comparator.comparing((Entry e) -> e.status() == Skill.Status.PENDING ? 0 : 1)
                        .thenComparing(e -> -usage(ix, e.id())).thenComparing(Entry::name, String.CASE_INSENSITIVE_ORDER))
                .limit(300).map(e -> adminDto(ix, e)).toList();
    }

    public AdminSkillDetail adminDetail(Long id) {
        Index ix = index();
        Entry e = entry(ix, id);
        List<SpecLink> specs = new ArrayList<>();
        ix.bySpecialization().forEach((specId, m) -> {
            Integer w = m.get(id);
            if (w != null) {
                var l = taxonomy.specialization(specId);
                if (l != null) specs.add(new SpecLink(l.code(), l.name(), w));
            }
        });
        specs.sort(Comparator.comparingInt(SpecLink::weight).reversed());
        Entry into = e.mergedInto() == null ? null : ix.byId().get(e.mergedInto());
        return new AdminSkillDetail(adminDto(ix, e), refs(ix, ix.broader().get(id)), refs(ix, ix.narrower().get(id)),
                refs(ix, ix.related().get(id)), specs, into == null ? null : into.name());
    }

    @Transactional
    public AdminSkillDetail create(String name, Skill.Type type) {
        String c = clean(name);
        if (c.length() < 1 || c.length() > 40) throw ApiException.badRequest("INVALID_SKILL", "Use 1 to 40 characters");
        Entry existing = resolve(index(), c);
        if (existing != null) throw ApiException.conflict("SKILL_EXISTS", "\"" + c + "\" is already the skill " + existing.name());
        Skill s = new Skill();
        s.setKey(key(c));
        s.setName(c);
        s.setType(type == null ? Skill.Type.SKILL : type);
        s.setCreatedAt(Instant.now(clock));
        skills.save(s);
        aliases.save(alias(compact(c), s.getId(), c));
        reload();
        return adminDetail(s.getId());
    }

    @Transactional
    public AdminSkillDetail update(Long id, String name, Skill.Type type) {
        Skill s = active(id);
        if (name != null && !clean(name).equals(s.getName())) {
            String c = clean(name);
            Entry other = resolve(index(), c);
            if (other != null && other.id() != id) throw ApiException.conflict("SKILL_EXISTS", "\"" + c + "\" is already the skill " + other.name());
            s.setName(c);
            s.setKey(key(c));
            if (!aliases.existsById(compact(c))) aliases.save(alias(compact(c), id, c));
        }
        if (type != null) s.setType(type);
        reload();
        return adminDetail(id);
    }

    @Transactional
    public AdminSkillDetail approve(Long id) {
        Skill s = skills.findById(id).orElseThrow(() -> ApiException.notFound("Skill"));
        if (s.getStatus() == Skill.Status.MERGED) throw ApiException.conflict("SKILL_MERGED", "This skill was merged");
        s.setStatus(Skill.Status.ACTIVE);
        reload();
        return adminDetail(id);
    }

    /**
     * {@code id} was a duplicate of {@code intoId}: its jobs, spellings and profession links move over, and it keeps a
     * pointer so anything still naming it finds the right skill.
     */
    @Transactional
    public AdminSkillDetail merge(Long id, Long intoId) {
        if (id.equals(intoId)) throw ApiException.badRequest("SKILL_MERGE_SELF", "Choose another skill");
        Skill from = skills.findById(id).orElseThrow(() -> ApiException.notFound("Skill"));
        Skill into = active(intoId);
        if (from.getStatus() == Skill.Status.MERGED) throw ApiException.conflict("SKILL_MERGED", "This skill was already merged");
        jdbc.update("delete from opportunity_skills os where os.skill_id = ? and exists (select 1 from opportunity_skills x "
                + "where x.opportunity_id = os.opportunity_id and x.skill_id = ?)", id, intoId);
        jdbc.update("update opportunity_skills set skill_id = ? where skill_id = ?", intoId, id);
        jdbc.update("update skill_aliases set skill_id = ? where skill_id = ?", intoId, id);
        jdbc.update("""
                insert into specialization_skills (specialization_id, skill_id, weight)
                select specialization_id, ?, weight from specialization_skills where skill_id = ?
                on conflict (specialization_id, skill_id) do update set weight = greatest(specialization_skills.weight, excluded.weight)""",
                intoId, id);
        jdbc.update("delete from specialization_skills where skill_id = ?", id);
        jdbc.update("delete from skill_relations where from_id = ? or to_id = ?", id, id);
        jdbc.update("update skills set merged_into_id = ? where merged_into_id = ?", intoId, id);
        from.setStatus(Skill.Status.MERGED);
        from.setMergedIntoId(into.getId());
        reload();
        return adminDetail(intoId);
    }

    /** Not a skill at all (spam, a sentence): removed from jobs too. Merged-in duplicates must be handled first. */
    @Transactional
    public void delete(Long id) {
        Skill s = skills.findById(id).orElseThrow(() -> ApiException.notFound("Skill"));
        Integer pointing = jdbc.queryForObject("select count(*) from skills where merged_into_id = ?", Integer.class, id);
        if (pointing != null && pointing > 0) throw ApiException.conflict("SKILL_HAS_MERGES", "Other skills were merged into this one; merge it instead");
        jdbc.update("delete from opportunity_skills where skill_id = ?", id);
        jdbc.update("delete from skill_aliases where skill_id = ?", id);
        jdbc.update("delete from skill_relations where from_id = ? or to_id = ?", id, id);
        jdbc.update("delete from specialization_skills where skill_id = ?", id);
        skills.delete(s);
        reload();
    }

    @Transactional
    public AdminSkillDetail addAlias(Long id, String alias) {
        active(id);
        String c = clean(alias), ac = compact(c);
        if (ac.isEmpty() || c.length() > 60) throw ApiException.badRequest("INVALID_SKILL", "Use 1 to 60 characters");
        SkillAlias existing = aliases.findById(ac).orElse(null);
        if (existing != null) {
            if (existing.getSkillId().equals(id)) return adminDetail(id);
            Entry owner = index().byId().get(existing.getSkillId());
            throw ApiException.conflict("ALIAS_TAKEN", "\"" + c + "\" already means " + (owner == null ? "another skill" : owner.name()));
        }
        aliases.save(alias(ac, id, c));
        reload();
        return adminDetail(id);
    }

    @Transactional
    public AdminSkillDetail removeAlias(Long id, String alias) {
        Skill s = active(id);
        String ac = compact(alias);
        if (ac.equals(compact(s.getName()))) throw ApiException.badRequest("ALIAS_IS_NAME", "That's the skill's own name");
        aliases.findById(ac).filter(a -> a.getSkillId().equals(id)).ifPresent(aliases::delete);
        reload();
        return adminDetail(id);
    }

    /** BROADER: {@code id} becomes part of {@code otherId}. Loops are refused. */
    @Transactional
    public AdminSkillDetail addRelation(Long id, SkillRelation.Type type, Long otherId) {
        active(id);
        active(otherId);
        if (id.equals(otherId)) throw ApiException.badRequest("SKILL_RELATION_SELF", "Choose another skill");
        if (type == SkillRelation.Type.BROADER) {
            Index ix = index();
            Set<Long> below = new HashSet<>();
            Deque<Long> todo = new ArrayDeque<>(List.of(id));
            while (!todo.isEmpty()) { Long x = todo.pop(); if (below.add(x)) todo.addAll(ix.narrower().getOrDefault(x, Set.of())); }
            if (below.contains(otherId)) throw ApiException.badRequest("SKILL_RELATION_CYCLE", "That would make a loop: it's already part of this skill");
            relations.save(new SkillRelation(id, otherId, type));
        } else {
            relations.save(new SkillRelation(Math.min(id, otherId), Math.max(id, otherId), type));
        }
        reload();
        return adminDetail(id);
    }

    /** {@code otherId}: for BROADER, the broader skill, or the narrower one when this skill is the broader side. */
    @Transactional
    public AdminSkillDetail removeRelation(Long id, SkillRelation.Type type, Long otherId) {
        if (type == SkillRelation.Type.BROADER) {
            relations.deleteById(new SkillRelation.Key(id, otherId, type));
            relations.deleteById(new SkillRelation.Key(otherId, id, type));
        } else {
            relations.deleteById(new SkillRelation.Key(Math.min(id, otherId), Math.max(id, otherId), type));
        }
        reload();
        return adminDetail(id);
    }

    @Transactional
    public AdminSkillDetail link(Long id, String specializationCode, int weight) {
        active(id);
        if (weight < 1 || weight > 10) throw ApiException.badRequest("INVALID_WEIGHT", "Use 1 to 10");
        Long specId = taxonomy.specializationId(specializationCode);
        if (specId == null) throw ApiException.badRequest("INVALID_SPECIALIZATION", "Choose a specialization");
        links.save(new SpecializationSkill(specId, id, (short) weight));
        reload();
        return adminDetail(id);
    }

    @Transactional
    public AdminSkillDetail unlink(Long id, String specializationCode) {
        Long specId = taxonomy.specializationId(specializationCode);
        if (specId != null) links.deleteById(new SpecializationSkill.Key(specId, id));
        reload();
        return adminDetail(id);
    }

    // ================================================================== index

    private Entry resolve(Index ix, String cleaned) {
        Long id = ix.aliasToId().get(compact(cleaned));
        Entry e = id == null ? null : ix.byId().get(id);
        for (int hops = 0; e != null && e.mergedInto() != null && hops < 10; hops++) e = ix.byId().get(e.mergedInto());
        return e == null || e.status() == Skill.Status.MERGED ? null : e;
    }

    /** Close spellings of active skills: a typo or two away, or a longer name starting the same. */
    private List<SkillDto> didYouMean(Index ix, String qc) {
        if (qc.length() < 4) return List.of();
        int max = qc.length() <= 6 ? 1 : qc.length() <= 12 ? 2 : 3;
        Map<Long, Integer> best = new HashMap<>();
        Map<Long, String> via = new HashMap<>();
        for (var a : ix.aliasToId().entrySet()) {
            Entry e = ix.byId().get(a.getValue());
            if (e == null || e.status() != Skill.Status.ACTIVE) continue;
            String ac = a.getKey();
            int d = Math.abs(ac.length() - qc.length()) > max ? Integer.MAX_VALUE : distance(qc, ac, max);
            if (d > max) continue;
            if (d < best.getOrDefault(e.id(), Integer.MAX_VALUE)) {
                best.put(e.id(), d);
                via.put(e.id(), compact(e.name()).equals(ac) ? null : aliasName(ix, e.id(), ac));
            }
        }
        return best.entrySet().stream()
                .sorted(Comparator.comparing((Map.Entry<Long, Integer> x) -> x.getValue()).thenComparing(x -> -usage(ix, x.getKey())))
                .limit(3).map(x -> dto(ix.byId().get(x.getKey()), via.get(x.getKey()))).toList();
    }

    /** Edit distance, giving up once it's over {@code max}. */
    static int distance(String a, String b, int max) {
        int[] prev = new int[b.length() + 1], cur = new int[b.length() + 1];
        for (int j = 0; j <= b.length(); j++) prev[j] = j;
        for (int i = 1; i <= a.length(); i++) {
            cur[0] = i;
            int rowMin = cur[0];
            for (int j = 1; j <= b.length(); j++) {
                int cost = a.charAt(i - 1) == b.charAt(j - 1) ? 0 : 1;
                cur[j] = Math.min(Math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
                rowMin = Math.min(rowMin, cur[j]);
            }
            if (rowMin > max) return max + 1;
            int[] t = prev; prev = cur; cur = t;
        }
        return prev[b.length()];
    }

    private static boolean wordStarts(String name, String qk) {
        String n = name.toLowerCase(Locale.ROOT);
        for (String w : n.split("[^\\p{L}\\p{N}+#&]+")) if (!w.isEmpty() && w.startsWith(qk)) return true;
        return n.startsWith(qk);
    }

    private static String aliasName(Index ix, long id, String ac) {
        for (String[] a : ix.aliasesOf().getOrDefault(id, List.of())) if (a[0].equals(ac)) return a[1];
        return ac;
    }

    private static long usage(Index ix, long id) { return ix.usage().getOrDefault(id, new long[2])[0]; }

    private static SkillDto dto(Entry e, String matchedAlias) { return new SkillDto(e.name(), e.type(), e.status(), matchedAlias); }

    private static List<SkillDto> dtos(Index ix, Set<Long> ids) {
        return ids == null ? List.of() : ids.stream().map(ix.byId()::get).filter(Objects::nonNull)
                .filter(e -> e.status() == Skill.Status.ACTIVE).sorted(Comparator.comparing(Entry::name, String.CASE_INSENSITIVE_ORDER))
                .map(e -> dto(e, null)).toList();
    }

    private static List<Ref> refs(Index ix, Set<Long> ids) {
        return ids == null ? List.of() : ids.stream().map(ix.byId()::get).filter(Objects::nonNull)
                .sorted(Comparator.comparing(Entry::name, String.CASE_INSENSITIVE_ORDER)).map(e -> new Ref(e.id(), e.name())).toList();
    }

    private AdminSkillDto adminDto(Index ix, Entry e) {
        long[] u = ix.usage().getOrDefault(e.id(), new long[2]);
        List<String> names = ix.aliasesOf().getOrDefault(e.id(), List.of()).stream().map(a -> a[1])
                .filter(n -> !compact(n).equals(compact(e.name()))).sorted(String.CASE_INSENSITIVE_ORDER).toList();
        return new AdminSkillDto(e.id(), e.name(), e.type(), e.status(), u[0], u[1], names, e.createdAt());
    }

    private Entry entry(Index ix, Long id) {
        Entry e = ix.byId().get(id);
        if (e == null) throw ApiException.notFound("Skill");
        return e;
    }

    private Skill active(Long id) {
        Skill s = skills.findById(id).orElseThrow(() -> ApiException.notFound("Skill"));
        if (s.getStatus() == Skill.Status.MERGED) throw ApiException.conflict("SKILL_MERGED", "This skill was merged");
        return s;
    }

    private static SkillAlias alias(String key, Long skillId, String name) {
        SkillAlias a = new SkillAlias();
        a.setAliasKey(key);
        a.setSkillId(skillId);
        a.setName(name);
        return a;
    }

    private Index index() {
        Index ix = index;
        if (ix == null || ix.loadedAt().plus(RELOAD).isBefore(Instant.now(clock))) ix = reload();
        return ix;
    }

    /** Within a transaction the reload sees its own changes (Hibernate flushes before the queries). */
    private synchronized Index reload() {
        Map<Long, Entry> byId = new HashMap<>();
        for (Skill s : skills.findAll()) {
            byId.put(s.getId(), new Entry(s.getId(), s.getName(), s.getType(), s.getStatus(), s.getMergedIntoId(), s.getCreatedAt()));
        }
        Map<String, Long> aliasToId = new HashMap<>();
        Map<Long, List<String[]>> aliasesOf = new HashMap<>();
        for (SkillAlias a : aliases.findAll()) {
            aliasToId.put(a.getAliasKey(), a.getSkillId());
            aliasesOf.computeIfAbsent(a.getSkillId(), k -> new ArrayList<>()).add(new String[] {a.getAliasKey(), a.getName()});
        }
        Map<Long, Set<Long>> broader = new HashMap<>(), narrower = new HashMap<>(), related = new HashMap<>();
        for (SkillRelation r : relations.findAll()) {
            if (r.getType() == SkillRelation.Type.BROADER) {
                broader.computeIfAbsent(r.getFromId(), k -> new HashSet<>()).add(r.getToId());
                narrower.computeIfAbsent(r.getToId(), k -> new HashSet<>()).add(r.getFromId());
            } else {
                related.computeIfAbsent(r.getFromId(), k -> new HashSet<>()).add(r.getToId());
                related.computeIfAbsent(r.getToId(), k -> new HashSet<>()).add(r.getFromId());
            }
        }
        Map<Long, Map<Long, Integer>> bySpec = new HashMap<>();
        for (SpecializationSkill l : links.findAll()) {
            bySpec.computeIfAbsent(l.getSpecializationId(), k -> new HashMap<>()).put(l.getSkillId(), (int) l.getWeight());
        }
        Map<Long, long[]> usage = skills.usage().stream().collect(Collectors.toMap(
                r -> ((Number) r[0]).longValue(), r -> new long[] {((Number) r[1]).longValue(), ((Number) r[2]).longValue()}));
        Index ix = new Index(byId, aliasToId, aliasesOf, broader, narrower, related, bySpec, usage, Instant.now(clock));
        index = ix;
        return ix;
    }

    /** New skills from a job: reload once the job is saved, so the usage counts include it. */
    private void reloadAfterCommit() {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override public void afterCommit() { reload(); }
            });
        } else {
            reload();
        }
    }
}
