# Everyday-Help Skills Implementation Plan

## Overview

Roadmap S-22 (FR-022). A resident can add everyday-help skills to their profile: a seventh category, "Pomoc codzienna", with nine skills that have no level. The skills count on the aggregated map and can carry a neighbour course; they have no weight in any crisis type. S-24 (help requests) needs them: without everyday skills a request could name only crisis skills, and a resident with no specialist skill has nothing to put in the profile.

## Current State Analysis

- The taxonomy is data: `skill_categories` and `skills` (`supabase/migrations/20260927120000_resident_profile_schema.sql:16`), seeded by `20260927120100_seed_skills_taxonomy.sql` with 6 categories and 30 skills. It changes only by migration. `has_level = false` already exists (equipment, "Osoba silna fizycznie"), and the trigger `profile_skills_check_level` enforces it.
- The profile form, the map filter and the course form read categories and skills from the database (`getTaxonomy`, `src/lib/services/profile.ts:32`), so a new category appears in all three without code. Names in English and Ukrainian come from `src/lib/i18n/messages/taxonomy.ts`; a slug the catalogue lacks falls back to the Polish name.
- The crisis ranking joins `profile_skills` to `crisis_type_skills` (`20261019120000_data_visibility_controls.sql:297`), and the coverage view reads only that matrix (`20261020130000_crisis_skill_coverage.sql:54`). A skill with no matrix row cannot change a score and cannot appear as a gap.
- `profile_is_matchable` (`20261019120000_data_visibility_controls.sql:79`) is true when the resident has any skill with `use_in_crisis`, whatever the skill. The profile page turns it into the status line (`src/pages/profil.astro:74`), and `SkillsPicker.tsx:98` shows a "Używaj w kryzysie" checkbox under every checked skill.
- The map counts every skill: `profile_counts_on_map` needs any skill for the "all skills" view (threshold 5), and a category view counts skills of that category (threshold 10). A category with no snapshot yet is refreshed on first use (`ensure_skills_density_fresh`).
- Courses accept any skill the organiser holds (`create_course`, `20261021120000_neighbour_courses.sql:393`).
- The Polish privacy notice names no category, so its pinned hash does not change.

## Desired End State

A resident opens `/profil` in any of the three languages and sees "Pomoc codzienna" as the last category, with nine skills. Ticking one opens nothing underneath: no level and no "Używaj w kryzysie" field; a short hint under the category name says why. A profile with a location and only everyday skills reads as complete for everyday help and says that a coordinator will not look for it in a crisis. The map has a seventh filter and counts everyday skills in both views under the existing thresholds. A course can be tied to an everyday skill. A crisis activated on the same residents gives the same ranking, coverage and teams as before.

Verify: `npm run test:db`, `npm run test:unit`, `npx astro check`, `npm run lint`, `npm run build`, `npm run smoke`, then a walk on staging in three languages.

### Key Discoveries:

- `src/lib/i18n/taxonomy.test.ts:36` reads only the first seed migration and asserts 6 and 30. It does not see a later migration, so it must be extended; the group plan's note that it "already fails" on a mismatch is wrong.
- Three existing skills (`osoba-silna-fizycznie`, `rezerwista`, `zolnierz-wot`) are in no crisis matrix either and still show the crisis checkbox. Crisis use therefore cannot be derived from the matrix without changing them; it is marked on the category.
- `src/pages/kursy.astro:64` translates course skill names by looking up the Polish name, so Polish skill names must stay unique across the whole taxonomy.
- `supabase/seed.sql:76` and `scripts/perf-crisis.sql:48` draw random skills from all of `skills` after `setseed`. With nine more rows the same seed would give every demo resident different skills.
- `src/pages/mapa.astro:29` builds category objects by hand, so a new field on `SkillCategoryDTO` fails the type check there until it is passed through.
- The open S-07 branches (PRs #128 to #131) do not redefine `profile_is_matchable`, `get_my_profile` or `save_my_profile`, so there is no migration conflict with them.

## What We're NOT Doing

- No weight for an everyday skill in any crisis type, and no everyday skill in a team template (FR-022).
- No level for everyday skills.
- No change to map thresholds, noise or the snapshot functions. Everyday skills count in "all skills" (owner's decision), so that view no longer means crisis readiness only; the map's copy does not claim it does.
- No restriction on courses: any skill the organiser holds still works.
- No new consent version and no change to the privacy notice or the consent sentence.
- No change for the three existing skills that are in no crisis matrix.
- No rejection of `skill_crisis_off` for an everyday skill on the server: the value is stored and has no effect.
- No change to the "Bez numeru telefonu…" status line, which a profile with only everyday skills still sees.
- Help requests, reports, notifications, history and remote help (S-23 to S-27).

## Implementation Approach

One expand-only migration adds a flag on the category (`used_in_crisis`), the category and its skills, and a narrower `profile_is_matchable`. The crisis readers need no change because they already work from the matrix. The app then learns the flag through the taxonomy DTO: the picker hides the crisis field for such a category, and the profile page picks its status from a small pure function. Both phases go on one branch and reach production in one promotion.

## Critical Implementation Details

**Production runs old code for a few minutes after the migration.** The migration is pushed to production right before the promotion PR merges. In that window the old code shows the new category with Polish names in every language and with the crisis checkbox, and a resident who saves only everyday skills reads the existing "Żadna z Twoich umiejętności nie jest używana w kryzysach" status. Nothing breaks, so no extra step is needed, but do not push the migration to production earlier than the promotion.

**Slugs are permanent.** S-24 will store them on help requests. Do not rename a slug after the migration has reached staging.

## Phase 1: Database: category, skills and the matching rule

### Overview

The taxonomy gains the category and nine skills, a profile with only everyday skills stops being matchable, and tests pin that the crisis path is unchanged.

### Changes Required:

#### 1. Migration

**File**: `supabase/migrations/20261128120000_everyday_help_skills.sql`

**Intent**: Add the everyday-help category and skills, mark the category as taking no part in crises, and make `profile_is_matchable` ignore skills of such a category.

**Contract**:

- `skill_categories.used_in_crisis boolean not null default true`. The table-level `SELECT` grant already covers it; no new grant.
- Category `('codzienne', 'Pomoc codzienna', sort 7, used_in_crisis false)`.
- Nine skills in `codzienne`, all `has_level = false`, in this order:

| Slug                             | Polish name                    |
| -------------------------------- | ------------------------------ |
| `zakupy`                         | Zakupy i drobne sprawunki      |
| `odsniezanie`                    | Odśnieżanie                    |
| `prace-w-ogrodzie`               | Prace w ogrodzie               |
| `opieka-nad-zwierzeciem`         | Opieka nad zwierzęciem         |
| `towarzystwo-i-rozmowa`          | Towarzystwo i rozmowa          |
| `pomoc-przy-przeprowadzce`       | Pomoc przy przeprowadzce       |
| `drobne-naprawy`                 | Drobne naprawy domowe          |
| `pomoc-z-telefonem-i-komputerem` | Pomoc z telefonem i komputerem |
| `pomoc-w-sprawach-urzedowych`    | Pomoc w sprawach urzędowych    |

- `create or replace function public.profile_is_matchable(uuid)`: as in `20261019120000`, but the skill must have `use_in_crisis` and belong to a category with `used_in_crisis`. Same signature, volatility, `security invoker` and grants.
- No row in `crisis_type_skills` or `team_role_skills`. Write the two inserts in the same row shape as the first seed migration, so the unit test in phase 2 can parse both files with one pattern.

#### 2. Database tests

**File**: `supabase/tests/everyday_help_skills_test.sql` (new)

**Intent**: Pin the seed, the level rule, the matching rule and that crisis results do not change. Follow the fixture style of `crisis_ranking_test.sql` and the density helpers of `public_skills_density_test.sql`.

**Contract**: cases, each named in the test:

- Seed: `codzienne` has sort 7 and `used_in_crisis = false`; the six older categories have `true`; nine skills, all without a level.
- No everyday skill has a row in `crisis_type_skills` or `team_role_skills`.
- Level rule: an everyday skill saved with a level raises `level_not_applicable`.
- Matchable: only everyday skills → false; an everyday skill plus a crisis skill → true; an everyday skill plus a crisis skill with `use_in_crisis` off → false.
- Ranking: two residents at the same distance with the same crisis skill, one of them also holding all nine everyday skills, get the same score, and `matched_skills` lists no everyday skill; a resident inside the radius with only everyday skills has no row in `crisis_matches`.
- Coverage: `get_crisis_coverage` returns no everyday skill for any crisis type.
- Map: ten residents with only everyday skills in one square appear in `get_skills_density('codzienne')` and in the all-skills view; nine stay hidden in the category view.
- Courses: an eligible resident creates a course tied to an everyday skill.

#### 3. Generated types

**File**: `src/db/database.types.ts`

**Intent**: Regenerate with `npm run db:types` so `skill_categories` carries `used_in_crisis`.

**Contract**: the only diff is the new column in `Row`, `Insert` and `Update` of `skill_categories`.

#### 4. Demo seed and performance script

**File**: `supabase/seed.sql`, `scripts/perf-crisis.sql`

**Intent**: Keep the demo residents and the performance baseline as they are today, and give the demo map the seventh category.

**Contract**: the random skill draw in both files takes only skills of categories with `used_in_crisis`, so the `setseed` sequence and every resident's existing skills stay identical. `seed.sql` then gives one or two everyday skills to roughly 40% of residents, chosen from a per-resident hash (as the availability block does), not from `random()`.

### Success Criteria:

#### Automated Verification:

- Migration and seed apply on a clean database: `npx supabase db reset`
- Database tests pass: `npm run test:db`
- Type check passes: `npx astro sync && npx astro check`
- Linting passes: `npm run lint`

#### Manual Verification:

- After `db reset`, the demo residents' crisis skills are unchanged: the same exercise scenario gives the same first ten rows as before the migration
- `scripts/perf-crisis.sql` still passes (activation under 1 s, radius filter on `profiles_location_idx`)
- Migration applied to staging with `npm run db:push:staging`, after a `--dry-run` that lists only this migration

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase. Phase blocks use plain bullets; the checkboxes live in `## Progress`.

---

## Phase 2: App: names, profile and checks

### Overview

The category and its skills have names in three languages, the profile treats them as everyday-only, and the smoke test and the group plan are brought up to date.

### Changes Required:

#### 1. Taxonomy catalogue

**File**: `src/lib/i18n/messages/taxonomy.ts`

**Intent**: Name the category and the nine skills in Polish, English and Ukrainian. The Polish names equal the migration's `name_pl`.

**Contract**: one more key in `categories`, nine more in `skills`, in all three objects; the header comment says seven categories.

| Slug                             | English                       | Ukrainian                          |
| -------------------------------- | ----------------------------- | ---------------------------------- |
| `codzienne` (category)           | Everyday help                 | Повсякденна допомога               |
| `zakupy`                         | Shopping and small errands    | Покупки та дрібні доручення        |
| `odsniezanie`                    | Clearing snow                 | Прибирання снігу                   |
| `prace-w-ogrodzie`               | Garden work                   | Роботи в саду                      |
| `opieka-nad-zwierzeciem`         | Looking after a pet           | Догляд за твариною                 |
| `towarzystwo-i-rozmowa`          | Company and conversation      | Товариство та розмова              |
| `pomoc-przy-przeprowadzce`       | Help with moving house        | Допомога з переїздом               |
| `drobne-naprawy`                 | Small home repairs            | Дрібний домашній ремонт            |
| `pomoc-z-telefonem-i-komputerem` | Help with a phone or computer | Допомога з телефоном і комп’ютером |
| `pomoc-w-sprawach-urzedowych`    | Help with official paperwork  | Допомога в офіційних справах       |

The Ukrainian text waits for a native reader (Open Roadmap Question 13), like the rest of the catalogue.

#### 2. Taxonomy test

**File**: `src/lib/i18n/taxonomy.test.ts`

**Intent**: Check the catalogue against both taxonomy migrations, so a later mismatch fails.

**Contract**: the seed-comparison test reads `20260927120100_seed_skills_taxonomy.sql` and `20261128120000_everyday_help_skills.sql`, expects 7 categories and 39 skills, and adds one assertion that Polish skill names are unique.

#### 3. Taxonomy DTO and service

**File**: `src/types.ts`, `src/lib/services/profile.ts`, `src/pages/mapa.astro`

**Intent**: Carry the category flag to the pages.

**Contract**: `SkillCategoryDTO.usedInCrisis: boolean`, filled by `getTaxonomy` from `used_in_crisis`. `mapa.astro` passes it through where it rebuilds the categories.

#### 4. Skills picker

**File**: `src/components/profile/SkillsPicker.tsx`

**Intent**: Under a category that takes no part in crises, show a one-line hint below the category name and no "Używaj w kryzysie" field. A checked everyday skill opens no indented block, because it has neither a level nor the crisis field.

**Contract**: behaviour keyed on `category.usedInCrisis`, never on the slug `codzienne`. The hint is referenced by the fieldset's `aria-describedby`.

#### 5. Profile status

**File**: `src/lib/profile-status.ts` (new), `src/lib/profile-status.test.ts` (new), `src/pages/profil.astro`

**Intent**: Choose the status line in one tested place, with a new state for a profile that holds only everyday skills.

**Contract**: a pure function from the profile and the taxonomy to one of five states, with relative and `import type` imports only so `node:test` loads it:

| State            | When                                                                     | Line shown                           |
| ---------------- | ------------------------------------------------------------------------ | ------------------------------------ |
| `paused`         | a pause is in effect                                                     | unchanged                            |
| `complete`       | complete and matchable                                                   | unchanged ("Profil kompletny")       |
| `noCrisisSkills` | complete, not matchable, holds a skill of a crisis category              | unchanged, with its existing hint    |
| `everydayOnly`   | complete, not matchable, every skill is of a category with no crisis use | new, tone "done", with a second line |
| `incomplete`     | otherwise                                                                | unchanged                            |

The unit test has one case per row, plus a profile with an everyday skill and a switched-off crisis skill (→ `noCrisisSkills`).

#### 6. Profile messages

**File**: `src/lib/i18n/messages/profile.ts`

**Intent**: Three new strings in each language. Existing strings stay as they are, including those the smoke test asserts.

**Contract**:

- `status.everydayOnly`: "Profil kompletny dla pomocy codziennej."
- `status.everydayOnlyHint`: "W kryzysie koordynator szuka innych umiejętności. Dodaj je, jeśli chcesz pomagać także wtedy."
- `skills.everydayHint`: "Do pomocy sąsiedzkiej na co dzień. Nie mają poziomu i nie biorą udziału w kryzysach."

#### 7. Smoke test

**File**: `scripts/smoke.mjs`

**Intent**: Check that the map serves the new category.

**Contract**: one read-only check next to the existing category check: `GET /api/mapa?kategoria=codzienne` answers 200.

#### 8. Group plan and roadmap

**File**: `context/foundation/neighbour-help-plan.md`, `context/foundation/roadmap.md`

**Intent**: The slice's plan wins over the group plan, so correct it.

**Contract**: in the group plan's S-22 section and "Decisions waiting for the owner": nine skills with the split slugs, the `used_in_crisis` flag and the status rule, the corrected sentence about `taxonomy.test.ts`, decision 1 marked as taken. In the roadmap's S-22 block, both Unknowns marked as resolved on 2026-11-28.

### Success Criteria:

#### Automated Verification:

- Unit tests pass, including the taxonomy, catalogue and profile-status tests: `npm run test:unit`
- Type check passes: `npx astro check`
- Linting passes: `npm run lint`
- Build passes: `npm run build`
- Database tests still pass: `npm run test:db`
- Smoke passes against the local preview with `ENABLED_LOCALES=pl,en,uk`: `npm run smoke`

#### Manual Verification:

- `/profil` in Polish, English and Ukrainian, at phone and computer width: "Pomoc codzienna" is the last category, with the hint, nine skills, no level and no crisis field
- A profile with a location and only everyday skills shows the new status; adding a crisis skill turns it into "Profil kompletny"; switching that skill's crisis use off shows the existing "Żadna z Twoich umiejętności…" line
- `/mapa` has the seventh filter in each language and shows squares for it on the demo data
- `/kursy`: the course form offers an everyday skill, and the course shows its name in the chosen language
- A crisis exercise as coordinator: ranking, coverage and teams show no everyday skill
- On staging after the merge: the same walk in three languages, and an exercise run before and after gives the same ranking
- The owner has read the English and Ukrainian names, or accepted them as waiting for a native reader

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human before the PR to `master`.

---

## Testing Strategy

### Unit Tests:

- Catalogue equals both taxonomy migrations (7 categories, 39 skills, unique Polish names)
- Every profile status state, including the mixed profile
- `catalogues.test.ts` already covers equal keys and non-empty text for the new strings

### Integration Tests:

- `supabase/tests/everyday_help_skills_test.sql`: seed, level rule, matchable rule, unchanged ranking, coverage, map thresholds for the new category, a course on an everyday skill
- The existing suites run unchanged; none counts categories or skills

### Manual Testing Steps:

1. Reset the local database and open `/profil` with a fresh account; tick "Zakupy i drobne sprawunki" only, set a location, save. Expect the new status.
2. Add "Elektryk" with a level and save. Expect "Profil kompletny".
3. Open `/mapa`, choose "Pomoc codzienna". Expect squares from the demo data.
4. Create a course tied to "Pomoc z telefonem i komputerem".
5. As coordinator, start an exercise and read the ranking, coverage and teams.
6. Repeat 1 to 3 in English and Ukrainian.

## Performance Considerations

`profile_is_matchable` gains two primary-key joins and runs once per matched resident inside `activate_crisis`. The cost is negligible, but the ranked list has a 3-second budget, so phase 1 reruns `scripts/perf-crisis.sql`. The map gains one more snapshot, refreshed lazily once a day like the others.

## Migration Notes

Expand only: one new column with a default, new rows, one replaced function with the same signature. Order: `npm run db:push:staging`, the branch preview, merge to `master`, then `npx supabase migration list --linked` and `npx supabase db push` right before the promotion PR merges. A code rollback leaves the category in the database; residents may already hold its skills, so the category is never removed by a rollback. Removing it later would be a contract migration of its own.

## References

- Group plan: `context/foundation/neighbour-help-plan.md` (S-22 section)
- Roadmap: `context/foundation/roadmap.md` (S-22), PRD FR-022
- First taxonomy seed: `supabase/migrations/20260927120100_seed_skills_taxonomy.sql`
- Matching rule and crisis use per skill: `supabase/migrations/20261019120000_data_visibility_controls.sql:79`
- Catalogue pattern from S-19: `src/lib/i18n/messages/taxonomy.ts`, `src/lib/i18n/taxonomy.test.ts`

## Progress

> Convention: `- [ ]` pending, `- [x]` done. Append ` — <commit sha>` when a step lands. Do not rename step titles. See `references/progress-format.md`.

### Phase 1: Database: category, skills and the matching rule

#### Automated

- [x] 1.1 Migration and seed apply on a clean database — c0603a3
- [x] 1.2 Database tests pass — c0603a3
- [x] 1.3 Type check passes — c0603a3
- [x] 1.4 Linting passes — c0603a3

#### Manual

- [x] 1.5 Demo residents' crisis skills unchanged after reset — c0603a3
- [x] 1.6 Performance script still passes — c0603a3
- [x] 1.7 Migration applied to staging after a dry run — c0603a3

### Phase 2: App: names, profile and checks

#### Automated

- [x] 2.1 Unit tests pass — 46c4fc4
- [x] 2.2 Type check passes — 46c4fc4
- [x] 2.3 Linting passes — 46c4fc4
- [x] 2.4 Build passes — 46c4fc4
- [x] 2.5 Database tests still pass — 46c4fc4
- [x] 2.6 Smoke passes against the local preview — 46c4fc4

#### Manual

- [x] 2.7 Profile shows the category correctly in three languages and two widths — 46c4fc4
- [x] 2.8 Profile status follows the three skill combinations — 46c4fc4
- [ ] 2.9 Map has the seventh filter and shows squares for it
- [x] 2.10 Course form offers an everyday skill — 46c4fc4
- [x] 2.11 Crisis exercise shows no everyday skill — 46c4fc4
- [ ] 2.12 Staging walk in three languages with an unchanged exercise ranking
- [ ] 2.13 Owner has read or accepted the English and Ukrainian names
