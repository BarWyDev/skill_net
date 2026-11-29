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
