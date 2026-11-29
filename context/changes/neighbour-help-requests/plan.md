# Neighbour Help Requests Implementation Plan

## Overview

Roadmap S-24 (PRD FR-024). A resident asks for help tied to one skill from the taxonomy, with a short description, for 14 days. Only eligible neighbours who declared that skill, in the same 2 km square or the eight around it, see the request, with no name and no contact. A neighbour offers help, optionally with a short note. The person asking sees each offer with the skill level, the account age as a band and the note, accepts the ones they choose, and only accepted helpers read the details (place, time, contact). Either side can undo an acceptance. Reporting (S-23) covers requests and offers.

This is the slice that reverses a PRD non-goal, so the narrowing in FR-024 is the whole design: no board of offers, no browsing without the skill, no chat, no identity on either side.

## Current State Analysis

- Courses are the model. `courses` and `course_signups` have RLS on, no policies and no client privileges; every read and write is a security-definer function (`supabase/migrations/20261021120000_neighbour_courses.sql:86`, `:113`).
- Who may take part is one function, `course_resident_eligible` (`:201`): a location, no move in the last 7 days, an account older than 14 days, a confirmed email, a consent. It does **not** check pause; the group plan said it did. Pause only hides a paused organiser's courses, through `course_hidden_reason` (`supabase/migrations/20261129120000_content_reports.sql:187`).
- Squares come from `density_square` (courses migration `:161`); a square is shown only when it is in the all-skills snapshot, which `ensure_skills_density_fresh` refreshes lazily once a day (`:176`).
- `check_course_text` (`:129`) normalises text, checks length and refuses a phone number or an email in **every** field, meeting details included. The same rule lives in `src/lib/course-text.ts`.
- Reports (S-23) are built for one kind. `content_reports.kind` and `content_moderation_events.kind` are checked against `('course')` (reports migration `:48`, `:75`), and `report_content` (`:484`), `content_decision_check` (`:695`), `operator_hide_content` (`:724`), `operator_restore_content` (`:778`) and both operator lists (`:597`, `:655`) read `public.courses` directly. `content_reported_by` and `purge_content_reports` are already generic. `supabase/tests/content_reports_test.sql:220` asserts that the kind `help_request` is refused.
- Skills on a profile are `profile_skills (user_id, skill_slug, level)`; the level is null for skills without one, which is all nine everyday skills (`supabase/migrations/20261128120000_everyday_help_skills.sql:30`). Account age is `auth.users.created_at`.
- The database has no scheduled jobs. Expiry is computed when data is read; old reports are purged lazily.
- On the app side: the page `src/pages/kursy.astro`, the components in `src/components/courses/`, nine endpoints of one shape in `src/pages/api/kursy/`, the service `src/lib/services/courses.ts` with its `Result` type, validation in `src/lib/validation/courses.ts`, the catalogue `src/lib/i18n/messages/courses.ts`. Forms are plain HTML POSTs; an error goes back through the flash cookie, which is bound to the target path (`src/lib/flash.ts`).
- The reports UI is course-worded: `ReportForm.astro` posts to `/api/kursy/zglos` (line 35), `ReportKind = "course"` (`src/lib/services/reports.ts:12`), and `src/lib/i18n/messages/reports.ts` says "kurs" and "organizator" in the hint, one reason label and three errors.
- The consent version is `2026-11-29` (`src/lib/consent.ts:7`); `src/lib/i18n/legal.test.ts` pins the Polish notice's hash per version. `supabase/seed.sql:49` and `supabase/tests/signup_consent_test.sql` write the version as a literal.
- `PROTECTED_ROUTES` (`src/middleware.ts:26`) has no `/pomoc`. The header shows `/kursy` to signed-in users only (`src/components/SiteHeader.astro:53`).

Missing: everything about requests and offers, the two new report kinds, the page, the notice wording.

## Desired End State

A signed-in, eligible resident opens `/pomoc`. In "Moje prośby" they pick any skill, write a description and send. The request is open for 14 days and can be renewed once. Neighbours in the nine squares who hold that skill see it in "Prośby w okolicy": the skill, the description, the square and the last day. One of them clicks "Mogę pomóc" and may add a note. The person asking sees the offer (level if the skill has one, account age as a band, the note), writes the details once, and accepts offer by offer with the details shown beside the button. An accepted helper reads the details in "Moje oferty pomocy". The helper can resign and the person asking can take an acceptance back or dismiss an offer; each side sees what the other did. A closed or expired request leaves the neighbours' list at once, accepted helpers keep the details for 7 more days, and 30 days after it ended the request and its offers are erased. A neighbour can report a request; the person asking can report an offer; the operator hides, restores or removes from the SQL editor. `/prywatnosc` describes all of this under a new consent version, and the header links to "Pomoc sąsiedzka".

Verification: the pgTAP suites `supabase/tests/neighbour_help_requests_test.sql` and `supabase/tests/help_reports_test.sql`, the unit tests, the smoke checks named below, and the staging walk at the end of Phase 5.

### Key Discoveries:

- Pause needs no exception. The request rule simply has no `paused` reason. A paused resident is still left out of the map's count, so in a square with exactly five people a pause can hide the square and the request with it; the person asking is told `square_hidden`.
- The person asking needs a handle to accept an offer. A helper's account id would let them recognise the same helper across requests, so `help_offers` gets its own `id`, and no function returns `helper_id` or `requester_id` to a client.
- `check_course_text` refuses contact everywhere, and FR-024 says the details hold contact. The rule needs a variant without the contact check, in SQL and in `src/lib/course-text.ts` together.
- Adding a parameter with a default to `check_course_text` would create an overload. The logic moves to a new function and the old one delegates, so its signature, owner and grants stay.
- The operator functions keep their arguments and result columns, so `create or replace` is enough and no owner or grant is lost. `operator_list_moderated_courses` reads only courses; a new list covers all kinds and the old one stays.
- `src/lib/report-reasons.test.ts:26` reads only the S-23 migration and expects exactly five reason lists. The new migrations repeat the list, so the test must read them too.
- `get_nearby_courses` returns Polish skill names and the page translates by matching names (`src/pages/kursy.astro:63`). The request functions return slugs instead.
- The flash cookie is bound to a path, so every `/api/pomoc/*` endpoint redirects errors to `/pomoc`.
- `supabase gen types` in CLI 2.120 prints unformatted output; S-23 formatted it by hand (see "Critical Implementation Details").

## What We're NOT Doing

- No board of offers, no request visible without the matching skill (not for everyday skills either), no chat, no reply to a note.
- No name, photo, exact place or distance of the other person. The person asking does not see which square a helper lives in.
- No notification of any kind. Email is S-25.
- No "Did the help take place?" question and no history. That is S-26; closing a request here asks nothing.
- No remote requests (S-27).
- No reopening of a closed request. Closing is final; the person asking adds a new request.
- No second renewal, and no separate details per accepted helper.
- No cap on the number of offers on one request, and no mark for neighbours that a request already has a helper.
- No action against a person: the operator hides a request or removes an offer, never bans or limits a resident (S-23's rule).
- No operator page, and no change to who reads reports (Open Roadmap Question 16).
- No different threshold for requests: three distinct reporters, as for courses.
- No retirement of consent versions `2026-10-21` or `2026-11-29`; each is a contract migration for a later promotion.
- No scheduled job; requests are erased lazily.
- No rename of the `course_*` helper functions that requests reuse.

## Implementation Approach

Database first, in two expand-only migrations. The first holds requests and offers with every rule a client can reach, so the whole flow can be driven from SQL. The second teaches the reports functions two new kinds. The moderation columns are created with the tables in the first migration and stay null until the second, so the visibility rule is written once.

The app follows in two phases split by person: the one asking, then the helper together with reporting, because the report forms sit in the helper's list and in the offers list. The notice, the consent switch, the operator's instructions and the header link come last, so the consent version changes once with final wording and the page is never one click away while half built.

Each phase is one PR to `master`. All five reach staging before the promotion; the default promotion carries S-23 as well.

## Critical Implementation Details

### States of an offer

An offer has four nullable timestamps, and every function derives the state the same way, in this order: `removed` (`operator_removed_at` set), `dismissed` (`dismissed_at` set), `withdrawn` (`withdrawn_at` set and `accepted_at` null), `resigned` (`withdrawn_at` and `accepted_at` both set), `accepted` (`accepted_at` set), otherwise `waiting`. Taking an acceptance back is a dismissal. A helper who withdrew or resigned may offer again on the same request, which resets the row to `waiting`; a dismissed or removed helper may not.

### When a request has ended

`ended_at` is `least(closed_at, expires_at)` once that moment is in the past (`least` ignores a null). Three clocks hang on it: the neighbours' list drops the request at `ended_at`; accepted helpers read the details until `ended_at + 7 days`; every read function ignores the request from `ended_at + 30 days`, and the next purge deletes it. Renewing an expired request moves `expires_at` forward, so `ended_at` moves with it.

### Lock order

Functions that touch a request and a per-user limit take the request row lock first and the advisory lock second, as `sign_up_for_course` and `report_content` do.

### Local database and generated types

The local Supabase is shared between worktrees. Before Phase 1, check that it is at `master`'s migrations (`npx supabase migration list --local`); if another worktree's migrations are in it, verify in a scratch copy instead: copy `supabase/` to a scratch directory, change `project_id` and the `543xx` ports in `config.toml`, and run `supabase db start`, `db reset` and `test db` there. After `npm run db:types`, format the file with `npx prettier --no-config --ignore-path /dev/null --no-semi --write src/db/database.types.ts`, or the diff is the whole file.

### Consent version before code

The Phase 1 migration publishes the new consent version; the app starts sending it only in Phase 5. The version must be on a database before code with the new constant talks to it: staging since Phase 1, production right before the promotion merges.

## Phase 1: Database: requests and offers

### Overview

One migration with the two tables, the text rule without the contact check, the visibility rule, the client functions and the new consent version row; a pgTAP suite that pins every rule; regenerated types. After this phase the whole flow works from SQL, and the app is unchanged.

### Changes Required:

#### 1. Migration

**File**: `supabase/migrations/<timestamp>_neighbour_help_requests.sql` (timestamp of the day it is written, later than `20261129120000`)

**Intent**: Store requests and offers and expose them only through functions, with the course rules for squares and eligibility plus one more: the viewer holds the request's skill. Expand only.

**Contract**:

Tables, both with RLS enabled, no policies and no client privileges:

- `help_requests`: `id`; `requester_id` referencing `profiles (user_id)` with `on delete cascade`; `skill_slug` referencing `skills (slug)`; `description text not null`; `details text`; `created_at`; `expires_at timestamptz not null`; `renewed_at`; `closed_at`; and the five moderation columns with the checks `courses` has (`content_changed_at`, `reports_hidden_at`, `reports_cleared_at`, `operator_hidden_at`, `operator_hidden_reason`). Indexes on `requester_id`, on `skill_slug`, and on `expires_at` and `closed_at` for the purge.
- `help_offers`: `id uuid` primary key; `request_id` referencing `help_requests (id)` and `helper_id` referencing `profiles (user_id)`, both `on delete cascade`, unique together; `note text`; `offered_at`; `withdrawn_at`; `accepted_at`; `dismissed_at`; `operator_removed_at` and `operator_removed_reason` (the six reason slugs, both null or both set). Index on `(helper_id, offered_at)`.

Text rule:

- `check_resident_text(p_text, p_min, p_max, p_field, p_allow_contact boolean)` holds the logic of `check_course_text`; with `p_allow_contact` true it skips the phone and email test. No client may execute it.
- `check_course_text` keeps its signature and delegates with `false`.
- Bounds and codes: description 20–500 (`help_description_invalid`, `help_description_contact`); details 0–500, contact allowed (`help_details_invalid`); offer note 0–200 (`offer_note_invalid`, `offer_note_contact`).

Helpers, security definer, owner `postgres`, no client execute:

- `help_request_hidden_reason(p_request help_requests) returns text`, in this order: `operator_hidden`, `reports_pending`, `closed`, `expired`, `no_location`, `recent_move` (the requester's), `square_hidden`, otherwise null. There is no `paused` and no `skill_removed`.
- `help_request_visible_to(p_request help_requests, p_viewer uuid) returns boolean`: the viewer is not the requester, the hidden reason is null, `course_resident_eligible(p_viewer) = 'ok'`, the viewer has a `profile_skills` row for the request's skill, and the two squares differ by at most one in each direction.
- `help_open_count(p_requester uuid)`: requests not closed and not expired; moderation does not matter.
- `help_offer_state(p_offer help_offers) returns text`: the order in "States of an offer".
- `purge_help_requests()`: deletes requests whose `ended_at` is older than 30 days.

Client functions, security definer, owner `postgres`, execute for `authenticated` only. Every one raises `not_authenticated` first.

- `create_help_request(p_skill_slug text, p_description text, p_details text) returns uuid`: `help_<eligibility>` from `course_resident_eligible` (for example `help_too_new`); `help_skill_unknown`; the text checks; the advisory lock `help_open:<uid>`; `help_limit_reached` at three open requests; insert with `expires_at = now() + 14 days`; purge. The requester need not hold the skill.
- `update_help_request(p_id uuid, p_description text, p_details text) returns void`: `help_not_found` unless the caller's own, not ended; `help_details_required` when the details would be emptied while an accepted offer exists; stamps `content_changed_at` only when the normalised description or details differ. The skill cannot change.
- `renew_help_request(p_id uuid) returns void`: `help_not_found`; `help_closed` when closed; `help_already_renewed`; for an expired request `help_limit_reached` at three open. Sets `expires_at = greatest(expires_at, now()) + 14 days` and `renewed_at`.
- `close_help_request(p_id uuid) returns void`: sets `closed_at`; `help_not_found` when not the caller's or already ended.
- `delete_help_request(p_id uuid) returns void`: hard delete of the caller's request in any state.
- `get_my_help_requests()`: purges first. One row per own request not yet past the 30 days: `id`, `skill_slug`, `category_slug`, `description`, `details`, `expires_on`, `renewed`, `is_closed`, `is_expired`, `erase_on`, `hidden_reason`, `moderation_reasons text[]`, `awaiting_review`, `waiting_count`, `accepted_count`. Dates are on the Warsaw calendar.
- `get_my_help_request_offers()`: one row per offer on the caller's requests in the states `waiting`, `accepted` and `resigned`: `offer_id`, `request_id`, `state`, `skill_level` (the helper's current level, null when the skill has none or the helper no longer holds it), `account_age` (`under_3_months`, `under_1_year`, `over_1_year`), `note`, `reported`. Ordered by request, accepted first, then by `offered_at`. Never a helper id, a square or a date.
- `get_nearby_help_requests()`: purges first. Nothing for a caller who is not eligible. Requests the caller sees by `help_request_visible_to`: `id`, `skill_slug`, `category_slug`, `description`, `cell jsonb`, `expires_on`, `offer_state` (the caller's own offer's state or null), `reported`. Ordered by square, then `expires_at`, then `id`. No count of offers, no creation date.
- `offer_help(p_request_id uuid, p_note text) returns void`: the note check; refresh the snapshot; lock the request row, `help_not_found` if absent; `help_own`; `help_not_found` unless visible; the advisory lock `help_offer:<uid>`; `help_already_offered` for a waiting or accepted offer; `help_offer_closed` for a dismissed or removed one; `help_offer_rate_limited` at ten offers by the caller in the last 24 hours, withdrawn ones included; insert, or reset a withdrawn or resigned row to waiting with the new note.
- `withdraw_help_offer(p_request_id uuid) returns void`: sets `withdrawn_at` on the caller's waiting or accepted offer, also after the request ended; else `help_offer_not_found`.
- `accept_help_offer(p_offer_id uuid) returns void`: locks the request row; `help_offer_not_found` unless the offer is on the caller's request and waiting; `help_not_open` when the request has ended or is operator-hidden; `help_details_required` when the details are empty; sets `accepted_at`. A request with reports pending can still accept.
- `dismiss_help_offer(p_offer_id uuid) returns void`: sets `dismissed_at` on a waiting, accepted or resigned offer on the caller's request; else `help_offer_not_found`.
- `get_my_help_offers()`: one row per offer of the caller on a request not past the 30 days, except withdrawn ones: `request_id`, `skill_slug`, `category_slug`, `description`, `note`, `state` (`waiting`, `accepted`, `resigned`, `dismissed`, `removed`), `request_ended`, `details`, `details_until`, `moderation` (`operator_hidden`, `reports_pending` or null), `removed_reason`, `reported`. `details` is non-null only for an accepted offer, while the request is not operator-hidden and `ended_at + 7 days` has not passed.

Eligibility and the 3×3 block for the page come from the existing `get_course_area()`; no new function.

Consent: `insert into public.consent_versions (version)` with the date Phase 1 is written, later than `2026-11-29`. No version is retired.

Owners and privileges for every new function in the style of `20261021120000_neighbour_courses.sql:857`.

#### 2. Database tests

**File**: `supabase/tests/neighbour_help_requests_test.sql` (new)

**Intent**: Pin every rule of the migration with the fixture helpers of `supabase/tests/neighbour_courses_test.sql` (residents placed by square, aged accounts, a square above k = 5), extended so a resident can be given a named skill.

**Contract**: cases for

- privileges: no client privilege on either table; each client function executable by `authenticated` and not `anon`; no helper executable by a client; `check_course_text` keeps its owner, grants and behaviour;
- text: description too short and too long; a phone number in the description refused; a phone number and an email in the details accepted; a note with a phone number refused;
- creating: an account 10 days old, a move 3 days ago and no location each refused with their code; an unknown skill; a requester who does not hold the skill succeeds; the fourth open request refused; a closed one frees a place;
- who sees it: a neighbour with the skill in the same square and in a diagonal square; a neighbour with another skill does not; one two squares away does not; a viewer who moved 3 days ago does not; the requester does not; a hidden square hides it and gives the requester `square_hidden`;
- pause: a paused requester's request stays visible in a square that stays above the threshold; a paused helper's offer stays in the requester's list;
- the helper drops the skill after offering: the offer stays, with a null level, and the request leaves that helper's nearby list;
- what the requester reads: level 2 for a levelled skill, null for an everyday skill; the three age bands at 2 months, 6 months and 2 years; the result has no column holding an account id;
- offering: twice refused; after a withdrawal accepted again as waiting; after a dismissal refused; the eleventh offer in 24 hours refused; own request refused;
- accepting: refused with empty details; refused on an expired request; succeeds while reports are pending; a second helper accepted later reads the same details;
- details: a waiting helper gets null; an accepted one gets the text; a resigned, a dismissed and a taken-back one get null; emptying the details with an accepted offer is refused;
- undoing: a resignation shows as `resigned` to the requester; a taken-back acceptance shows as `dismissed` to the helper;
- time: at 13 days the request is listed and at 15 it is not; an accepted helper reads the details 6 days after the end and not 8 days after; renewal at day 10 gives day 28; a second renewal refused; renewal of an expired request restores the neighbours' list and is refused with three others open; a closed request cannot be renewed;
- erasure by time: a request ended 31 days ago is absent from every list and deleted by the next call with its offers; one ended 29 days ago remains for its owner;
- deletion by the requester removes the offers.

#### 3. Erasure and consent tests

**Files**: `supabase/tests/unregister_and_erase_test.sql`, `supabase/tests/signup_consent_test.sql`

**Intent**: Prove that unregistering erases both sides at once, and keep the consent suite true with three unretired versions.

**Contract**: in the erasure suite, R holds a request with an offer from O, and an offer on Q's request; after R unregisters, R's request, the offer on it and R's own offer are gone, and Q's request remains; `plan()` grows accordingly. In the consent suite, the cases that mean "the version the app sends" keep `2026-11-29` until Phase 5 and the new version is asserted as published.

#### 4. Generated types

**File**: `src/db/database.types.ts`

**Intent**: Regenerate and format as "Critical Implementation Details" says.

**Contract**: the diff is the two tables and the new functions.

### Success Criteria:

#### Automated Verification:

- The migration applies on a clean database: `npx supabase db reset` (or the scratch copy)
- Database suites pass, including the new one and the unchanged course, reports and grants suites: `npm run test:db`
- Types are current: `npm run db:types` plus the formatting command leaves no diff after the commit
- Type checking passes with the app unchanged: `npx astro check`
- Linting passes: `npm run lint`
- Unit tests still pass: `npm run test:unit`

#### Manual Verification:

- In local Studio, with two test residents in one visible square, a request created with `create_help_request` is returned by `get_nearby_help_requests` for the one who holds the skill and not for the other
- An offer, an acceptance and a resignation made from SQL show the expected `state` and `details` on both sides
- The migration is pushed to staging: `npm run db:push:staging -- --dry-run` shows only this migration, then `npm run db:push:staging`

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase. Phase blocks use plain bullets — the corresponding `- [ ]` checkboxes for these items live in the `## Progress` section at the bottom of the plan.

---

## Phase 2: Database: reports on requests and offers

### Overview

A second migration widens the two kind checks and gives the reports functions a branch for `help_request` and one for `help_offer`. The operator can then list, hide, restore and remove from the SQL editor.

### Changes Required:

#### 1. Migration

**File**: `supabase/migrations/<timestamp>_help_request_reports.sql`

**Intent**: Requests are reported by the neighbours who read them and hidden at three reporters, exactly as courses. An offer is read by one person, so its report has no threshold: it dismisses the offer and goes to the operator.

**Contract**:

- The kind checks on `content_reports` and `content_moderation_events` accept `course`, `help_request` and `help_offer`. Read the constraints' real names from `pg_constraint` before dropping them.
- `report_content` keeps its signature and its order of checks; the course branch is unchanged. Per kind:
  - `help_request`: `report_own` for the requester; `report_not_found` unless the caller sees the request (`help_request_visible_to`) or holds a waiting or accepted offer on a request that is not operator-hidden; `subject_id` is the requester; the snapshot holds `description`, and `details` only when the caller's offer is accepted and the details are still readable to them; the three-reporter threshold and the protection after a restore work on the request's moderation columns.
  - `help_offer` (`p_item_id` is the offer's id): `report_not_found` unless the offer is on the caller's request and is waiting, accepted or resigned; `subject_id` is the helper; the snapshot holds the `note` (possibly null) and the request's `description`; no threshold; the offer's `dismissed_at` is set if it is not already.
  - "Once per text" uses the request's `content_changed_at`; an offer is reported once. The limit of five reports in 24 hours stays shared across kinds.
- `content_decision_check` accepts the three kinds.
- `operator_hide_content`: for `help_request` it sets the request's operator columns and clears `reports_hidden_at`; for `help_offer` it sets `operator_removed_at` and `operator_removed_reason`. Reports become `upheld` and a `hide` event is appended, as today.
- `operator_restore_content`: for `help_request` as for a course (clears the hidden state, sets `reports_cleared_at`); for `help_offer` it clears the removal and leaves `dismissed_at` as it is. Reports become `dismissed`; a `restore` event is appended. `item_deleted` and `nothing_to_decide` keep their meaning for every kind.
- `operator_list_content_reports` keeps its result columns: for a request `current_description` and `current_meeting_details` carry the description and the details and `current_title` is null; for an offer `current_description` carries the note. `item_state` gains `removed` for an offer.
- `operator_list_moderated_content()`, new, security invoker, no client execute: one row per course or request with a pending or operator-hidden state and per removed offer, with `kind`, `item_id`, `state`, `operator_reason`, `hidden_at`, `edited_since_hidden`, `undecided_reports` and the current texts. `operator_list_moderated_courses` is left as it is.
- The Phase 1 read functions already return `moderation_reasons`, `awaiting_review`, `moderation`, `removed_reason` and `reported`; this migration only makes them non-null by making reports possible. If Phase 1 stubbed any of them, replace the body here without changing the result columns.

#### 2. Database tests

**Files**: `supabase/tests/help_reports_test.sql` (new), `supabase/tests/content_reports_test.sql`

**Intent**: Pin the two branches, and correct the one assertion that said `help_request` is not a kind.

**Contract**: in the new suite, cases for

- who may report a request: a neighbour who sees it; a neighbour without the skill (`report_not_found`); the requester (`report_own`); an accepted helper after the request left the list;
- the snapshot of a request: description only for a viewer; description and details for an accepted helper; it survives the deletion of the request;
- the threshold: two reports leave the request listed; the third hides it from a fourth neighbour, refuses a new offer, and gives the requester `reports_pending` with the distinct reasons and no note; accepted helpers still read the details; an existing waiting offer can still be accepted;
- once per text and again after the requester edits the description;
- operator hide of a request: hidden for everyone; accepted helpers get null details and `moderation = 'operator_hidden'`; accepting is refused; an edit sets `awaiting_review`; restore brings it back and three further reports do not hide it;
- reporting an offer: only the requester of its request may; the offer becomes dismissed for both sides; a second report of the same offer is refused; no threshold state appears anywhere; the report counts toward the five in 24 hours;
- operator removal of an offer: the helper's row reads `removed` with the reason; a new offer by that helper on that request is refused; restore clears the removal and the offer stays dismissed;
- both lists: a request and an offer appear in `operator_list_content_reports` with the right texts and states, and in `operator_list_moderated_content`;
- events: one row per decision, with the right kind and no account id;
- privileges: the new list is not executable by a client; `report_content` keeps owner and grants.

In `content_reports_test.sql`, the "unknown kind" case at line 220 uses a kind that is still unknown; nothing else changes and the suite must stay green, which proves the course branch kept its behaviour.

#### 3. Erasure tests, reasons test, types

**Files**: `supabase/tests/unregister_and_erase_test.sql`, `src/lib/report-reasons.test.ts`, `src/db/database.types.ts`

**Intent**: Reports of the new kinds are erased with either account; the reason list cannot drift between three migrations.

**Contract**: the erasure suite gains a report on R's request and a report by R on an offer, both gone after R unregisters. `report-reasons.test.ts` reads the two new migrations as well and fails when any reason list in them differs from `REPORT_REASONS`. Types regenerated and formatted.

### Success Criteria:

#### Automated Verification:

- Both migrations apply on a clean database: `npx supabase db reset` (or the scratch copy)
- Database suites pass, including `help_reports_test.sql` and the corrected `content_reports_test.sql`: `npm run test:db`
- Unit tests pass, including the reason lists of all three migrations: `npm run test:unit`
- Types are current and formatted
- Type checking passes: `npx astro check`
- Linting passes: `npm run lint`

#### Manual Verification:

- In local Studio, a report on a request and one on an offer appear in `operator_list_content_reports()` with the snapshot
- `operator_hide_content('help_offer', …)` and `operator_restore_content('help_offer', …)` behave as described and each appends one event
- The migration is pushed to staging after a dry run that shows only this migration

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase.

---

## Phase 3: The person asking

### Overview

`/pomoc` exists, protected, with the section "Moje prośby": the form, the list with its states, and the offers of each request with accept, dismiss and take back. The page has no link in the header yet.

### Changes Required:

#### 1. Text rule in TypeScript

**Files**: `src/lib/course-text.ts`, `src/lib/course-text.test.ts`

**Intent**: Keep the SQL and TypeScript copies one rule.

**Contract**: `COURSE_TEXT_BOUNDS` gains `help_description` (20–500), `help_details` (0–500, contact allowed) and `offer_note` (0–200); a field marked as allowing contact skips the phone and email test. The codes are the ones the migration raises.

#### 2. Catalogue

**File**: `src/lib/i18n/messages/help.ts` (new)

**Intent**: Every string of the page in three languages, Polish as the shape.

**Contract**: keys `page`, `notices`, `errors` (one per code the Phase 1 functions raise, plus `invalid_form` and `generic`), `hidden` (one per hidden reason), `form`, `mine`, `offers`, and placeholders for `nearby` and `myOffers` filled in Phase 4. Wording that must be there:

- the form says not to put a name, an address or a phone number in the description, that only neighbours with this skill see it, and links to `/zasady`;
- the details field says that only people whose offer you accept read it, that a phone number is allowed here, and that it is erased 30 days after the request ends;
- above the accept button, the safety advice in two or three lines with a link to `/zasady#bezpieczne-spotkanie`, and the current details under the words "to zobaczy ta osoba";
- taking an acceptance back says plainly that the person has already read the details;
- a paused resident sees one line saying that the pause does not hide requests;
- counts use `plural()` from `src/lib/i18n/format.ts`.

#### 3. Types, validation and service

**Files**: `src/types.ts`, `src/lib/validation/help.ts` (new), `src/lib/services/help.ts` (new)

**Intent**: The shape of `src/lib/validation/courses.ts` and `src/lib/services/courses.ts`.

**Contract**: DTOs `MyHelpRequestDTO`, `HelpOfferForRequesterDTO`, and the unions `HelpHiddenReason`, `HelpOfferState`, `AccountAgeBand`; zod enums closed over them. Parsers `parseCreateHelpForm`, `parseUpdateHelpForm`, `parseHelpIdForm`, `parseDeleteHelpForm` (needs `confirm=1`), `parseOfferIdForm`. Service functions for every Phase 1 function this phase uses, returning `Result` and never logging input.

#### 4. Endpoints

**Files**: `src/pages/api/pomoc/{utworz,edytuj,odnow,zamknij,usun,przyjmij,odrzuc}.ts` (new), `src/middleware.ts`

**Intent**: Form POSTs in the shape of `src/pages/api/kursy/zapisz.ts`.

**Contract**: `POST` only; anonymous → `/auth/signin`; a failure goes back to `/pomoc` through the flash cookie; success redirects to `/pomoc?<param>=1` with the params `dodano`, `zapisano`, `odnowiono`, `zamknieto`, `usunieto`, `przyjeto`, `odrzucono`. `przyjmij` calls `accept_help_offer`; `odrzuc` calls `dismiss_help_offer` for both a dismissal and a taken-back acceptance. `PROTECTED_ROUTES` gains `/pomoc` and `/api/pomoc`.

#### 5. Page and components

**Files**: `src/pages/pomoc.astro` (new), `src/components/help/HelpRequestForm.astro`, `src/components/help/MyHelpRequests.astro`, `src/components/help/RequestOffers.astro` (new)

**Intent**: The page in the shape of `/kursy`, without JavaScript beyond the inline text check the course form has.

**Contract**:

- `Cache-Control: private, no-store`; notices from the query, errors from the flash cookie, the query stripped as on `/kursy`.
- The skill `<select>` lists every skill from `getTaxonomy`, grouped by category with `<optgroup>`, names through `skillName` and `categoryName`.
- Eligibility messages come from `get_course_area()`, as in `MyCourses.astro:188`; with three open requests the form is replaced by a note.
- Each request shows the skill, the description, the last day, its state (open, closed, expired with the erase date, hidden with the reason), and the buttons edit, renew (only when not yet renewed), close and delete.
- Under each request, its offers: level when present, the age band, the note, and the state. A waiting offer has "Przyjmij" (disabled with a hint while the details are empty) and "Nie, dziękuję"; an accepted one has "Cofnij"; a resigned one reads that the neighbour resigned and can be dismissed. With an accepted offer the request shows a reminder to close it when help is arranged.
- No report form yet.

#### 6. Smoke test

**File**: `scripts/smoke.mjs`

**Intent**: The page and its endpoints refuse anonymous callers.

**Contract**: read-only steps "pomoc redirects anonymous user" (GET `/pomoc` → 302 `/auth/signin`) and one "help … redirects anonymous user" per endpoint of this phase, each a POST with a nil id.

### Success Criteria:

#### Automated Verification:

- Unit tests pass, including the new bounds, the contact exception and the catalogue test for `help.ts`: `npm run test:unit`
- Type checking passes: `npx astro check`
- Linting passes: `npm run lint`
- The build passes: `npm run build`
- Database suites still pass: `npm run test:db`
- Smoke passes against the preview with `ENABLED_LOCALES=pl,en,uk`: `npm run smoke`

#### Manual Verification:

- Locally, an eligible resident adds a request for a skill they do not hold, edits it, renews it once and sees no renew button afterwards
- A phone number in the description shows its message; a phone number in the details is saved
- With an offer made from SQL, "Przyjmij" is disabled until the details are written, the details are shown beside the button, and after accepting the row reads accepted with "Cofnij"
- "Nie, dziękuję" and "Cofnij" remove the offer from the list
- The fourth request shows the limit note; a closed request shows its erase date
- A resident 10 days old and one who moved 3 days ago see why they cannot ask, with the date it ends
- The page reads correctly in English and Ukrainian at phone width

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase.

---

## Phase 4: The helper and reporting

### Overview

The two other sections, "Prośby w okolicy" with the map and "Moje oferty pomocy" with the details, the report forms for a request and for an offer, the moderation states on all three sections, and the rules page updated.

### Changes Required:

#### 1. Service, types and endpoints for the helper

**Files**: `src/types.ts`, `src/lib/validation/help.ts`, `src/lib/services/help.ts`, `src/pages/api/pomoc/{oferuj,wycofaj}.ts` (new)

**Intent**: Offer and withdraw, and the two helper lists.

**Contract**: DTOs `NearbyHelpRequestDTO` and `MyHelpOfferDTO`; `parseOfferHelpForm` (request id and the note through the `offer_note` rule). `oferuj` → `/pomoc?zaoferowano=1`; `wycofaj` → `/pomoc?wycofano=1`, for a withdrawal and a resignation.

#### 2. Reports for two more kinds

**Files**: `src/lib/services/reports.ts`, `src/lib/validation/reports.ts`, `src/lib/i18n/messages/reports.ts`, `src/components/courses/ReportForm.astro`, `src/components/courses/NearbyCourses.astro`, `src/components/courses/MySignups.astro`, `src/pages/api/pomoc/zglos.ts` (new)

**Intent**: One report form and one catalogue for three kinds, with wording that is true for each.

**Contract**:

- `ReportKind` is `"course" | "help_request" | "help_offer"`.
- `ReportForm.astro` takes the form's action, the kind, the item id and a label for screen readers; the two course components pass `/api/kursy/zglos` and `course`, and render as before.
- `/api/pomoc/zglos` accepts only `help_request` and `help_offer` in a hidden `kind` field and redirects to `/pomoc?zgloszono=1`; `/api/kursy/zglos` keeps sending `course`.
- In the catalogue, the hint and the errors `report_not_found`, `report_own` and `report_already_sent` are keyed by kind. The hint for an offer does not promise that the helper will not learn who reported, since only the person asking reads the note; it says the operator reads the report and that the offer disappears from the list. The label of `misleading` is reworded so it fits a course, a request and an offer. The slugs do not change.

#### 3. Sections for the helper

**Files**: `src/components/help/NearbyHelpRequests.astro`, `src/components/help/MyHelpOffers.astro` (new), `src/pages/pomoc.astro`, `src/components/help/MyHelpRequests.astro`, `src/components/help/RequestOffers.astro`, `src/lib/i18n/messages/help.ts`

**Intent**: A neighbour finds a request, offers, and reads the details once accepted; every state the other side or the operator caused is said in words.

**Contract**:

- Section order on the page: "Prośby w okolicy", "Moje oferty pomocy", "Moje prośby".
- "Prośby w okolicy": the map island `CoursesMap.tsx` with lettered squares, as in `NearbyCourses.astro:28`; a row shows the skill and its category, the description, the square's letter and the last day. "Mogę pomóc" opens a note field (`maxlength` 200) with the hint that the note must not hold contact details. A row with the caller's waiting or accepted offer reads "Zaoferowano pomoc"; with a dismissed or removed one it has no form. Each row has the report form or "Zgłoszone".
- An eligible resident with no skills, or with no request listed, sees the hint to add skills in `/profil`, including the everyday ones.
- "Moje oferty pomocy": per offer the skill, the description, the caller's note and the state. `waiting`: "czeka na odpowiedź", with withdraw. `accepted`: the details, the day until which they are shown, the safety advice link, and "Jednak nie mogę". `dismissed`: the person asking did not take the offer. `removed`: removed by the operator, with the reason and a link to `/zasady`. With `request_ended` and no details left: the request has ended. With `moderation = 'operator_hidden'`: hidden by the operator, no details. Each row with a waiting or accepted offer has the report form for the request.
- "Moje prośby": the moderation states of `MyCourses.astro:93` for `reports_pending` and `operator_hidden`, with the reasons, the `/zasady` link and "corrected, waiting" for `awaiting_review`. In `RequestOffers.astro`, every listed offer has the report form for the kind `help_offer`.
- `/pomoc` shows the notices for `zaoferowano`, `wycofano` and `zgloszono`.

#### 4. Rules page

**File**: `src/lib/i18n/messages/rules.ts`

**Intent**: The rules already say help is free; the reporting and operator sections speak only of courses.

**Contract**: the intro names help requests beside courses; `reporting.items` says where the button is on a request and on an offer, and that an offer you report disappears from your list; `operator.items` says the operator can hide a request and remove an offer, and what the author can do. Three languages. The smoke check's `112` stays.

#### 5. Smoke test

**File**: `scripts/smoke.mjs`

**Contract**: read-only steps for `POST /api/pomoc/oferuj`, `/api/pomoc/wycofaj` and `/api/pomoc/zglos` by an anonymous caller → 302 `/auth/signin`.

### Success Criteria:

#### Automated Verification:

- Unit tests pass, including the catalogues: `npm run test:unit`
- Type checking passes: `npx astro check`
- Linting passes: `npm run lint`
- The build passes: `npm run build`
- Database suites still pass: `npm run test:db`
- Smoke passes against the preview: `npm run smoke`

#### Manual Verification:

- Locally, with three residents in one visible square, the request is listed for the neighbour with the skill and not for the one without; the one without sees the hint to add skills
- The neighbour offers with a note; the person asking sees the note, the level or its absence, and the age band, and nothing else about the neighbour
- After acceptance the helper reads the details with the day they end; after "Jednak nie mogę" the person asking sees the resignation; after "Cofnij" the helper sees that the offer was not taken and no details
- A second accepted helper reads the same details
- A closed request leaves the neighbours' list at once and the accepted helper still reads the details
- Three neighbours report a request: it leaves a fourth neighbour's list, and the person asking sees the pending state with the reasons and no note
- The person asking reports an offer: it leaves the list, and `operator_list_content_reports()` shows it with the note
- After `operator_hide_content` on the request the accepted helper loses the details; after `operator_hide_content` on an offer the helper sees it removed with the reason
- The course report form on `/kursy` works as before
- The page, the forms and every state read correctly in English and Ukrainian, at phone width and at computer width

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase.

---

## Phase 5: Privacy notice, consent version and navigation

### Overview

The notice describes requests and offers, the app starts sending the consent version published in Phase 1, the operator's instructions cover the new kinds, the header links to the page, and the documents are corrected. The slice ends with the staging walk.

### Changes Required:

#### 1. Privacy notice

**Files**: `src/lib/i18n/messages/legal.ts`, `src/components/legal/PrivacyNotice.astro`

**Intent**: Say what a request and an offer store, who reads each part, and when it is erased. Polish is binding; English and Ukrainian are courtesy translations.

**Contract**: in `pl.privacy`, with the same keys in `en` and `uk`:

- `data.items` gains an item: help requests, if you use them: requests you send (the skill, the description, the details for accepted helpers, which may hold a contact you typed) and offers you make (the request, the optional note, and whether it was accepted);
- `purpose.items`: the existing "pomoc sąsiedzka na co dzień" item is worded to name requests matched to skills;
- a new paragraph `purpose.help`: a request is seen by signed-in residents from your square and the eight around it who declared that skill: the skill, the description and the square; nobody sees who asks; the details are read only by neighbours whose offer you accept, until 7 days after the request ends; the person asking sees of an offer only the level of the skill, how long the account has existed as a range, and the note; pausing does not hide your requests or offers;
- `purpose.reports` names requests and offers beside courses, and says that the person asking is the only one who can report an offer, so its author can guess who did;
- `retention.body` adds requests and offers to what deleting the account erases at once;
- a new paragraph `retention.help`: a request, its details and its offers are erased 30 days after the request is closed or expires, and at once when you delete it.

`PrivacyNotice.astro` renders the two new paragraphs.

#### 2. Consent version

**Files**: `src/lib/consent.ts`, `src/lib/i18n/legal.test.ts`, `supabase/seed.sql`, `supabase/tests/signup_consent_test.sql`

**Intent**: Tie the new wording to the version published in Phase 1.

**Contract**: `CURRENT_CONSENT_VERSION` becomes the Phase 1 version. `WORDING` keeps its entries and gains one: a new `notice` hash and the unchanged `consent` hash, since `CONSENT_LABEL` already names "pomocy sąsiedzkiej". The seed and the consent suite use the new version where they mean "the version the app sends"; `2026-11-29` becomes a "previous, still accepted" case.

#### 3. Navigation and smoke

**Files**: `src/components/SiteHeader.astro`, `src/lib/i18n/messages/common.ts`, `scripts/smoke.mjs`

**Intent**: The page becomes one click away, for signed-in users only.

**Contract**: a link to `/pomoc` between the courses link and the profile link, labelled `nav.help`: "Pomoc sąsiedzka" in Polish, so it is not read as help with the app. The header must still fit at phone width in all three languages. Smoke: after sign-in, the profile page body contains `href="/pomoc"`; the landing page for an anonymous visitor does not.

#### 4. Operator instructions and project documents

**Files**: `README.md`, `CLAUDE.md`, `context/foundation/neighbour-help-plan.md`, `context/foundation/roadmap.md`

**Intent**: The operator can decide a report on a request or an offer from the README alone, and the group documents say what was built.

**Contract**:

- README "Content reports": the three kinds, `operator_list_moderated_content()`, hiding and restoring a request, removing and restoring an offer with example notes, and that removing an offer does not touch the person's other offers.
- `CLAUDE.md`: `/pomoc` and `/api/pomoc` among the protected routes, the `help.ts` catalogue; the Auth line that still says errors travel as `?error=` is corrected to the flash cookie.
- Group plan, section S-24: the note on offers, the age band, contact allowed in the details, both sides undoing an acceptance, the 7 and 30 days, reports on offers, the five phases; "What the slices reuse" no longer says eligibility includes "not paused"; the path of S-23's plan points at the archive.
- Roadmap S-24: the four Unknowns struck through with their resolution.

### Success Criteria:

#### Automated Verification:

- Unit tests pass, including the pinned hashes for the new version: `npm run test:unit`
- Type checking passes: `npx astro check`
- Linting passes: `npm run lint`
- The build passes: `npm run build`
- Database suites pass: `npm run test:db`
- Smoke passes against the preview, including the header link and the privacy notice check: `npm run smoke`
- The course-material guard passes: `scripts/check-no-course-material.sh`

#### Manual Verification:

- The owner has read the new Polish paragraphs of `/prywatnosc` and accepts them
- `/prywatnosc` shows the new version date, and the translations show the Polish original below
- The header fits at phone width in Polish, English and Ukrainian, signed in and signed out
- On staging, an existing test account is sent to `/zgoda` once after the merge; a new Admin API account carries the new `consent_version`
- Staging walk with three accounts: the request is visible only to the neighbour with the skill; the details reach only the accepted helper; a resignation and a taken-back acceptance show on the other side
- Staging walk: a reported request is hidden after the third report and restored by the operator from the hosted SQL editor by following the README only; a reported offer is removed by the operator
- Staging walk: unregistering the helper removes the offer from the request at once; unregistering the person asking removes the request from the helper's lists at once
- The staging walk is repeated in English and Ukrainian, at phone width and at computer width

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful. The promotion to production is a separate step (see "Migration Notes").

---

## Testing Strategy

### Unit Tests:

- The text bounds for the three new fields; a phone number refused in a description and a note and accepted in the details
- `catalogues.test.ts` covers `help.ts` and the reworked `reports.ts` and `rules.ts` without a change
- `report-reasons.test.ts` reads all three migrations
- `legal.test.ts` pins the notice and the consent sentence of the new version

### Integration Tests:

- `supabase/tests/neighbour_help_requests_test.sql`: every rule listed in Phase 1
- `supabase/tests/help_reports_test.sql`: every rule listed in Phase 2
- `supabase/tests/unregister_and_erase_test.sql`: requests, offers and their reports erased on both sides
- `neighbour_courses_test.sql`, `content_reports_test.sql` (one corrected assertion) and `narrow_table_grants_test.sql` stay green, which proves the delegating text rule and the branched report functions kept their behaviour and no client grant appeared
- Smoke: `/pomoc` and its ten endpoints for an anonymous caller, the header link

### Manual Testing Steps:

1. Local: three residents in one visible square, one with the skill, one without; walk asking, offering, accepting, both ways of undoing, closing.
2. Local: move timestamps in Studio to see day 15, the end of the details at 7 days and the erase at 30.
3. Local: reports on a request and on an offer, and each operator call from Studio.
4. Staging: the consent gate after the merge of Phase 5.
5. Staging: the walks of Phase 5 in three languages and two widths.

## Performance Considerations

`get_nearby_help_requests` filters by the nine squares and the caller's skills before applying the visibility function, as `get_nearby_courses` does; with three open requests per resident the candidate set stays small. The purge is one indexed delete per page view. `offer_help` takes one row lock, one advisory lock and two indexed counts. Nothing here touches the crisis path or its 3-second target.

## Migration Notes

- Expand only. Code on production before the promotion never calls the new functions; `check_course_text` and the course branch of the report functions behave as before.
- Order for each migration: `npm run db:push:staging` before its PR merges; on production, `npx supabase migration list --linked` and `npx supabase db push` right before the promotion PR merges; read-only smoke after the deploy reaches 100%.
- The promotion sends every resident through `/zgoda` once, also when S-23's version `2026-11-29` is promoted in the same PR.
- The operator decides nothing on production between the migration push and the end of the deploy (S-23's rule).
- A Worker rollback does not undo the migrations. Older code has no `/pomoc`, so requests and offers stay in the database unseen and keep ageing toward their 30 days; residents who accepted the new consent version are asked again by the older code.
- The codes the functions raise and the kind slugs `help_request` and `help_offer` are permanent once the migrations reach staging.

## References

- Group plan: `context/foundation/neighbour-help-plan.md` (sections "What the slices reuse", "Rules for every slice", "S-24")
- Roadmap: `context/foundation/roadmap.md` (S-24; Open Roadmap Questions 15 and 16)
- Courses migration: `supabase/migrations/20261021120000_neighbour_courses.sql:129` (`check_course_text`), `:201` (`course_resident_eligible`), `:272` (`course_visible_to`), `:719` (`sign_up_for_course`), `:857` (owners and grants)
- Reports migration: `supabase/migrations/20261129120000_content_reports.sql:187` (`course_hidden_reason`), `:484` (`report_content`), `:724` and `:778` (operator decisions)
- S-23's plan: `context/archive/2026-11-28-content-reports-and-rules/plan.md`
- Page and endpoint pattern: `src/pages/kursy.astro`, `src/pages/api/kursy/zapisz.ts`, `src/components/courses/MyCourses.astro`
- Lessons: `context/foundation/lessons.md` (public cache headers; production code lags `master`)

## Progress

> Convention: `- [ ]` pending, `- [x]` done. Append ` — <commit sha>` when a step lands. Do not rename step titles. See `references/progress-format.md`.

### Phase 1: Database: requests and offers

#### Automated

- [x] 1.1 The migration applies on a clean database: `npx supabase db reset` (or the scratch copy) — d4b5bce
- [x] 1.2 Database suites pass, including the new one and the unchanged course, reports and grants suites: `npm run test:db` — d4b5bce
- [x] 1.3 Types are current: `npm run db:types` plus the formatting command leaves no diff after the commit — d4b5bce
- [x] 1.4 Type checking passes with the app unchanged: `npx astro check` — d4b5bce
- [x] 1.5 Linting passes: `npm run lint` — d4b5bce
- [x] 1.6 Unit tests still pass: `npm run test:unit` — d4b5bce

#### Manual

- [x] 1.7 In local Studio, a request is returned by `get_nearby_help_requests` for the resident who holds the skill and not for the other — d4b5bce
- [x] 1.8 An offer, an acceptance and a resignation made from SQL show the expected `state` and `details` on both sides — d4b5bce
- [x] 1.9 The migration is pushed to staging after a dry run that shows only this migration — d4b5bce

### Phase 2: Database: reports on requests and offers

#### Automated

- [x] 2.1 Both migrations apply on a clean database: `npx supabase db reset` (or the scratch copy) — e641304
- [x] 2.2 Database suites pass, including `help_reports_test.sql` and the corrected `content_reports_test.sql`: `npm run test:db` — e641304
- [x] 2.3 Unit tests pass, including the reason lists of all three migrations: `npm run test:unit` — e641304
- [x] 2.4 Types are current and formatted — e641304
- [x] 2.5 Type checking passes: `npx astro check` — e641304
- [x] 2.6 Linting passes: `npm run lint` — e641304

#### Manual

- [x] 2.7 In local Studio, a report on a request and one on an offer appear in `operator_list_content_reports()` with the snapshot — e641304
- [x] 2.8 `operator_hide_content` and `operator_restore_content` on an offer behave as described and each appends one event — e641304
- [x] 2.9 The migration is pushed to staging after a dry run that shows only this migration — e641304

### Phase 3: The person asking

#### Automated

- [x] 3.1 Unit tests pass, including the new bounds, the contact exception and the catalogue test for `help.ts`: `npm run test:unit` — 7917b4b
- [x] 3.2 Type checking passes: `npx astro check` — 7917b4b
- [x] 3.3 Linting passes: `npm run lint` — 7917b4b
- [x] 3.4 The build passes: `npm run build` — 7917b4b
- [x] 3.5 Database suites still pass: `npm run test:db` — 7917b4b
- [x] 3.6 Smoke passes against the preview with `ENABLED_LOCALES=pl,en,uk`: `npm run smoke` — 7917b4b

#### Manual

- [x] 3.7 An eligible resident adds a request for a skill they do not hold, edits it, renews it once and sees no renew button afterwards — 7917b4b
- [x] 3.8 A phone number in the description shows its message; a phone number in the details is saved — 7917b4b
- [x] 3.9 "Przyjmij" is disabled until the details are written, the details are shown beside the button, and after accepting the row reads accepted with "Cofnij" — 7917b4b
- [x] 3.10 "Nie, dziękuję" and "Cofnij" remove the offer from the list — 7917b4b
- [x] 3.11 The fourth request shows the limit note; a closed request shows its erase date — 7917b4b
- [x] 3.12 A resident 10 days old and one who moved 3 days ago see why they cannot ask, with the date it ends — 7917b4b
- [x] 3.13 The page reads correctly in English and Ukrainian at phone width — 7917b4b

### Phase 4: The helper and reporting

#### Automated

- [x] 4.1 Unit tests pass, including the catalogues: `npm run test:unit` — a0ac2a9
- [x] 4.2 Type checking passes: `npx astro check` — a0ac2a9
- [x] 4.3 Linting passes: `npm run lint` — a0ac2a9
- [x] 4.4 The build passes: `npm run build` — a0ac2a9
- [x] 4.5 Database suites still pass: `npm run test:db` — a0ac2a9
- [x] 4.6 Smoke passes against the preview: `npm run smoke` — a0ac2a9

#### Manual

- [x] 4.7 The request is listed for the neighbour with the skill and not for the one without; the one without sees the hint to add skills — a0ac2a9
- [x] 4.8 The person asking sees the note, the level or its absence, and the age band, and nothing else about the neighbour — a0ac2a9
- [x] 4.9 After acceptance the helper reads the details with the day they end; a resignation and a taken-back acceptance each show on the other side — a0ac2a9
- [x] 4.10 A second accepted helper reads the same details — a0ac2a9
- [x] 4.11 A closed request leaves the neighbours' list at once and the accepted helper still reads the details — a0ac2a9
- [x] 4.12 Three neighbours report a request: it leaves a fourth neighbour's list, and the person asking sees the pending state with the reasons and no note — a0ac2a9
- [x] 4.13 The person asking reports an offer: it leaves the list, and `operator_list_content_reports()` shows it with the note — a0ac2a9
- [x] 4.14 After `operator_hide_content` on the request the accepted helper loses the details; on an offer the helper sees it removed with the reason — a0ac2a9
- [x] 4.15 The course report form on `/kursy` works as before — a0ac2a9
- [x] 4.16 The page, the forms and every state read correctly in English and Ukrainian, at phone width and at computer width — a0ac2a9

### Phase 5: Privacy notice, consent version and navigation

#### Automated

- [x] 5.1 Unit tests pass, including the pinned hashes for the new version: `npm run test:unit` — 71c1eed
- [x] 5.2 Type checking passes: `npx astro check` — 71c1eed
- [x] 5.3 Linting passes: `npm run lint` — 71c1eed
- [x] 5.4 The build passes: `npm run build` — 71c1eed
- [x] 5.5 Database suites pass: `npm run test:db` — 71c1eed
- [x] 5.6 Smoke passes against the preview, including the header link and the privacy notice check: `npm run smoke` — 71c1eed
- [x] 5.7 The course-material guard passes: `scripts/check-no-course-material.sh` — 71c1eed

#### Manual

- [x] 5.8 The owner has read the new Polish paragraphs of `/prywatnosc` and accepts them — 71c1eed
- [ ] 5.9 `/prywatnosc` shows the new version date, and the translations show the Polish original below
- [ ] 5.10 The header fits at phone width in Polish, English and Ukrainian, signed in and signed out
- [ ] 5.11 On staging, an existing test account is sent to `/zgoda` once after the merge; a new Admin API account carries the new `consent_version`
- [ ] 5.12 Staging walk with three accounts: the request is visible only to the neighbour with the skill; the details reach only the accepted helper; a resignation and a taken-back acceptance show on the other side
- [ ] 5.13 Staging walk: a reported request is hidden after the third report and restored by the operator by following the README only; a reported offer is removed by the operator
- [ ] 5.14 Staging walk: unregistering the helper removes the offer at once; unregistering the person asking removes the request from the helper's lists at once
- [ ] 5.15 The staging walk is repeated in English and Ukrainian, at phone width and at computer width
