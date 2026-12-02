# Job categories for every profession

## Problem

Opportunities had one `roleCategory` taken from a fixed list of 14 values (`BACKEND`, `FRONTEND`, `DEVOPS`, …,
plus `MARKETING`, `SALES`, `FINANCE`, `HR`, `OTHER`). The list lived only in the web app and the backend accepted
any text. A mechanical or civil engineer had nowhere to go but "Other", there was no notion of the employer's
industry, and no skills.

## Model: four independent dimensions

A job is described along dimensions that don't depend on each other, so each stays short and works for any field:

| Dimension | Question it answers | Example (mechanical engineer) | Example (backend developer) | Stored as |
|---|---|---|---|---|
| **Profession** = field → specialization | What does the person do? | Engineering → Mechanical Engineering | Software & IT → Backend Development | `job_fields`, `job_specializations` (admin-managed) |
| **Industry** | What does the employer do? | Automotive | Banking & Financial Services | `industries` (admin-managed) |
| **Skills** | What tools or knowledge? | SolidWorks, HVAC, GD&T | Java, Spring, Kafka | `skills` (free tags, created on use) |
| **Title** | The employer's own words | "Senior HVAC Design Engineer" | "Backend Engineer II" | free text |

Plus the existing generic facets: **level** (Intern … Executive), **work mode**, **employment type**, **location**,
**company**.

Why separate them: a mechanical engineer can work at a car maker, an oil company or a software company. Mixing
profession and industry into one list ("Automotive Mechanical Engineer") explodes into thousands of entries;
keeping them apart means ~20 fields × ~8 specializations and ~25 industries cover almost every job, and they combine
freely.

### Profession: two levels, not one and not deep

- **Field** (about 20): Engineering, Software & IT, Data & AI, Finance & Accounting, Marketing & Communications,
  Sales & Business Development, Human Resources, Operations & Supply Chain, Healthcare & Medical, Legal, …
- **Specialization** (about 6–15 per field): Mechanical Engineering, Civil Engineering, Electrical Engineering, …;
  Accounting, Audit, Tax, …; Recruitment, Compensation & Benefits, …
- Every field ends with "Other <field>", so a job always has a home, and the admin can add a specialization when
  many jobs land in "Other".
- Two levels keep the picker short: people search "mech" and pick, or filter by a whole field ("all Engineering").

### Data model

```
job_fields          (id, code UNIQUE, name, sort, active)
job_specializations (id, field_id → job_fields, code UNIQUE, name, sort, active)
industries          (id, code UNIQUE, name, sort, active)
skills              (id, key UNIQUE  -- lower-case, single-spaced, name)
opportunity_skills  (opportunity_id, skill_id)

opportunities      + field_id, specialization_id (required), industry_id   (role_category removed)
companies          + industry_id     (default industry for that company's posts)
candidate_interests+ field_id, specialization_id, industry_id             (role_category removed)
```

- **Codes** (`mechanical-engineering`) are stable and used in the API and links; names can be renamed by the admin.
- **Admin-managed in the database**, not an enum: adding "Petroleum Engineering" needs no deploy. Deactivating
  hides it from pickers while existing jobs keep it.
- `field_id` is stored next to `specialization_id` so "all Engineering" is a simple indexed filter.
- **Skills** are open: typing a new skill creates it; the same skill in another case ("java" / "Java") is one skill.
  Suggestions come from the most used skills.

## API

- `GET /api/v1/taxonomy` (public, cached): fields with their specializations, industries, levels.
- `GET /api/v1/skills?q=` suggestions.
- `GET /api/v1/opportunities?q=&field=&specialization=&industry=&skill=&companyId=&seniority=&workMode=&employmentType=&location=`
  — every filter optional and combined with AND. `q` matches the title, the specialization and the skills.
- Posting: `specialization` (required), `industry` (defaults to the company's), `skills` (up to 15).
- Job alerts: any mix of field or specialization, industry, company, technology/keyword, level, location. All set
  parts must match.
- Admin: `/api/v1/admin/taxonomy/...` to add, rename and hide fields, specializations and industries; a company's
  industry is set on the admin Companies page (or by the first job posted for it).

## User experience

- **Search:** one search box (title, profession, skills) + one **profession picker** (type to find; pick a whole
  field or one specialization) + location. Everything else (industry, company, level, work mode, type) sits under
  "More filters", so the default screen stays simple.
- **Cards** show the specialization, the industry and up to 4 skills; clicking a skill filters by it.
- **Posting:** profession picker (required), industry (pre-filled from the company), skills with suggestions.
- **Job alerts:** the same pickers, so "Civil Engineering in Construction" or "any Finance job at Nokia" are one alert each.

## Migration of existing data

The old values map onto the new model (e.g. `BACKEND` → Software & IT › Backend Development, `DATA` → Data & AI,
`MARKETING` → Marketing & Communications). Old alerts on broad values (`DATA`, `MARKETING`, `SALES`, `FINANCE`,
`HR`, `DESIGN`) become alerts on the whole field, so nobody loses matches.

## Skills: one shared list

A strict tree (industry → profession → skill category → skill) was considered and rejected: skills belong to many
professions (SQL, Excel, AutoCAD), depth differs by field, and new skills people add can't be placed in a tree
automatically. Instead:

```
skills                (id, key, name, type SKILL|TOOL|CERTIFICATION, status ACTIVE|PENDING|MERGED, merged_into_id, created_by)
skill_aliases         (alias_key PK, skill_id, name)   -- every spelling, squeezed to letters/digits/+#&
skill_relations       (from_id, to_id, type)           -- BROADER: Spring Boot → Spring Framework; RELATED: Spring Boot ~ Hibernate
specialization_skills (specialization_id, skill_id, weight 1-10)
```

- **Same skill, any spelling:** "Spring Boot", "spring-boot" and "springboot" are one alias key. Trailing versions
  are dropped ("Java 17" → Java). The suggestion shows the real name with the spelling that matched.
- **Did you mean:** close spellings (an edit or two away) are offered, never merged automatically, so Java and
  JavaScript, or C and C#, stay apart.
- **Job titles** ("Java Developer") are refused as skills; the skill inside is suggested instead (Java).
- **New skills** work right away on the job that uses them, wait for review (PENDING, not suggested to others), and
  are approved automatically once three different people use them. Admins approve, merge (the duplicate's jobs and
  spellings move over, and it keeps a pointer so nothing breaks) or delete them under Admin → Skills.
- **Search and alerts:** a broader skill finds the narrower ones (Spring → Spring Boot jobs), not the other way
  round. Related skills are shown as suggestions only. A search for any spelling finds the skill's jobs.
- **Posting:** with a specialization chosen, its typical skills are offered as one-click chips.
- **Starter content:** about 390 curated skills with aliases, relations and profession links across all fields
  (V19). Skills typed before V19 that are another spelling of a curated skill were merged into it.

Later: import a broader set from ESCO (check its license), standard job titles mapped to specializations, and skills
on job seeker profiles for match scoring.
