---
change_id: everyday-help-skills
title: "Everyday-help skills: a seventh taxonomy category with no level"
status: implementing
created: 2026-11-28
updated: 2026-11-29
---

## Notes

Roadmap S-22 (FR-022). Plan: `plan.md`, brief: `plan-brief.md`. Group plan: `context/foundation/neighbour-help-plan.md`.

Decisions taken with the owner on 2026-11-28: nine skills (the group plan's eight, with clearing snow and garden work as two skills, because a help request in S-24 goes to people with exactly one skill); the "Używaj w kryzysie" field is hidden under everyday skills and a profile that holds only everyday skills gets its own status and is not matchable; everyday skills count in the map's "all skills" view as well as in their own filter; a course may be tied to an everyday skill. No everyday skill has a weight in any crisis type (FR-022).

PR #162 was merged on 2026-11-28. The plans for S-22 and S-23 are in PR #163 (`docs/neighbour-help-plans-s22-s23`); the implementation branch `feat/everyday-help-skills` starts from that branch.

## Phase 1 adaptations

- `scripts/perf-crisis.sql` called `activate_crisis` without a reason and had failed with `reason_required` since the meaningful-reasons migration. Both calls now pass one, so the script runs again.
- `src/db/database.types.ts` was edited by hand (three lines): `npm run db:types` with the installed CLI rewrites the whole file in another format.
- The clean-database run, the database tests and the performance script ran on a separate local database (a copy of `supabase/` with its own project id and ports), because the usual local database is shared with other worktrees and a reset there would drop their migrations.
- The demo seed was compared before and after: the 1252 crisis-skill rows of the 500 residents have the same hash, and three exercise scenarios give the same rows under the old and the new `profile_is_matchable`. Tied rows change position between any two activations, because the tie-break hashes the crisis id; compare by rank, not by position.
- Performance on 20,500 profiles: activation in about 230 ms, radius filter on `profiles_location_idx`.
- The migration was pushed to staging on 2026-11-29, after a dry run that listed only it. Staging runs the old code until this branch merges: it shows the new category with Polish names and the crisis checkbox.

## Phase 2 adaptations

- `taxonomy.test.ts` keeps a list of taxonomy migrations (`TAXONOMY_MIGRATIONS`). A later migration that adds a category or a skill must be added to it, or the test does not see it.
- The category row in the new migration ends with the `used_in_crisis` flag, so the test's category pattern accepts an optional trailing boolean.
- `profileStatus` treats a skill the taxonomy does not list as a crisis skill, so such a profile reads the existing "Żadna z Twoich umiejętności…" line.
- The worktree had no `.husky/_`, so the pre-commit hook did not run for the phase 1 commits. `npx husky` was run before the phase 2 commit; lint and the course-material check were run by hand on the phase 1 tree and passed. Prettier then reformatted the roadmap table (the `in-progress` cell is wider), which is why the phase 2 diff touches many roadmap lines.
- The migration was applied by hand to the shared local database and recorded in its migration history, so the preview and the smoke test could run without a reset.
- Local walk on 2026-11-29 (preview on port 4401, account `s20-coordinator@example.test`): the picker and the three status lines in English; the category and skill names in Polish and Ukrainian; phone width in Polish; the map's seventh filter; a course on "Zakupy i drobne sprawunki" shown with its English name; the heat-wave exercise matched 165 people, as before the change, and showed no everyday skill. Squares for the new category on demo data were checked in SQL on the separate database (one square), not in the browser: the shared local database was seeded before this change.
- Rows 2.9 (squares for the new category were seen only in SQL), 2.12 and 2.13 stay open until the staging walk after the merge.
