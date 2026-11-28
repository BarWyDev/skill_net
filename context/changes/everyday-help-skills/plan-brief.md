# Everyday-Help Skills — Plan Brief

> Full plan: `context/changes/everyday-help-skills/plan.md`
> Group plan: `context/foundation/neighbour-help-plan.md` (S-22 section)

## What & Why

Roadmap S-22 (FR-022). Residents get a seventh skill category, "Pomoc codzienna", with nine everyday skills that have no level. It gives a resident with no specialist skill something to put in the profile, and it is what S-24 (help requests) will match on. The skills never affect a crisis.

## Starting Point

The taxonomy is data in two tables, seeded with 6 categories and 30 skills; the profile, the map filter and the course form read it from the database. The crisis ranking and coverage work only from the crisis matrix, so a skill with no matrix row is invisible to them already. What does not fit yet: every checked skill shows a "Używaj w kryzysie" field, and a profile with any skill counts as ready for crises.

## Desired End State

In any of the three languages a resident ticks everyday skills in the profile with no level and no crisis field. A profile holding only such skills reads "complete for everyday help" and says a coordinator will not look for it in a crisis. The map has a seventh filter and counts these skills under the usual thresholds. A crisis on the same residents gives the same ranking, coverage and teams as before.

## Key Decisions Made

| Decision                           | Choice                                                          | Why (1 sentence)                                                                                      | Source     |
| ---------------------------------- | --------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- | ---------- |
| List of skills                     | Nine: the group plan's eight, with snow and garden split        | A help request goes to people with exactly one skill, so a joined skill would match the wrong people. | Plan       |
| Crisis field under everyday skills | Hidden; a profile with only everyday skills gets its own status | The field would change nothing, and "Profil kompletny" would promise a crisis role that never comes.  | Plan       |
| How crisis use is marked           | A flag on the category, `used_in_crisis`                        | Three existing skills are in no crisis matrix either, so the matrix cannot be the rule.               | Plan       |
| Map                                | Everyday skills count in "all skills" and in their own filter   | FR-022 says so, and courses and later help requests show only in squares the all-skills view shows.   | Plan       |
| Courses                            | A course may be tied to an everyday skill                       | Phone and paperwork help are the most natural neighbour courses.                                      | Plan       |
| Crisis weight                      | None, in any crisis type or team template                       | FR-022.                                                                                               | PRD        |
| Consent                            | No new consent version                                          | The privacy notice names no category and no new kind of data is stored.                               | Group plan |
| Position                           | Last category (sort 7)                                          | It is the default and can be changed later; slugs cannot.                                             | Plan       |

## Scope

**In scope:**

- One migration: the category flag, the category, nine skills, a narrower `profile_is_matchable`
- A pgTAP suite pinning the seed, the level rule, the matching rule and an unchanged crisis path
- Names in Polish, English and Ukrainian; the taxonomy test checked against both migrations
- Profile: hidden crisis field with a hint, a new status state from a tested pure function
- Demo seed and performance script kept stable; one smoke check; group plan corrected

**Out of scope:**

- Any crisis weight or team role for an everyday skill
- Changes to map thresholds or the snapshot functions
- Restrictions on courses
- Privacy notice, consent version
- S-23 to S-27

## Architecture / Approach

The crisis readers already ignore skills outside the matrix, so the database needs only one behavioural change: `profile_is_matchable` requires a skill whose category has `used_in_crisis`. The flag travels to the app in the taxonomy DTO. The skills picker keys on it to hide the crisis field, and the profile page asks a pure function, `profileStatus(profile, taxonomy)`, which of five states to show. Nothing in the app tests for the slug `codzienne`.

## Phases at a Glance

| Phase                                               | What it delivers                                                            | Key risk                                                              |
| --------------------------------------------------- | --------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| 1. Database: category, skills and the matching rule | Migration, pgTAP suite, generated types, stable seed and performance script | A changed matching rule on the crisis path; pinned by ranking tests   |
| 2. App: names, profile and checks                   | Names in three languages, profile behaviour, smoke check, corrected docs    | A missing translation is visible at once; Ukrainian not yet proofread |

**Prerequisites:** PR #162 (roadmap for S-22 to S-27) merged to `master`; the local Supabase running; `.staging-db-url` in the worktree.
**Estimated effort:** one to two sessions, one branch, one promotion with no new consent version.

## Open Risks & Assumptions

- Slugs are permanent once the migration reaches staging; S-24 will store them.
- For a few minutes around the promotion, production runs old code on the new data: the category shows with Polish names and the crisis field. Harmless, but the migration must not be pushed to production earlier.
- The "all skills" view of the map now includes everyday helpers, so it no longer reads as crisis readiness alone.
- The Ukrainian names wait for a native reader (Open Roadmap Question 13).
- A rollback of the code leaves the category in the database; it is not removed.

## Success Criteria (Summary)

- A resident adds an everyday skill in each language and sees an honest status about crises.
- The map shows the seventh category under the usual anonymity thresholds.
- A crisis exercise on staging returns the same ranking before and after the change.
