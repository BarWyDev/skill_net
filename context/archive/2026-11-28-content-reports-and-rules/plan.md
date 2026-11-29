# Content Reports and Community Rules Implementation Plan

## Overview

Roadmap S-23 (PRD FR-023). A signed-in resident can report a neighbour course with a reason from a fixed list. A course reported by three residents is hidden until the operator decides; the operator hides or restores it from the Supabase SQL editor; the organiser sees that the course is hidden and why. Anyone can read the community rules, with advice on meeting a stranger safely, at `/zasady`.

The slice comes before help requests (S-24) on purpose: a request is the first content written by a person who may be vulnerable, and it must not ship without a way to flag abuse. The reports table and the operator functions are built so S-24 adds the kind `help_request` without a new design.

## Current State Analysis

- Courses live in `courses` and `course_signups`, with no client privileges; every read and write goes through security-definer functions (`supabase/migrations/20261021120000_neighbour_courses.sql:86`, `:113`).
- One function says why a course is hidden, in a fixed order (`course_hidden_reason`, same file `:243`), and one decides who sees it (`course_visible_to`, `:272`). The organiser's list, the neighbours' list, signing up and the sign-up list all call them.
- The organiser's list returns the first hidden reason (`get_my_courses`, `:567`); the app parses it with a closed zod enum (`src/lib/services/courses.ts:43`) and counts open courses from it (`src/components/courses/MyCourses.astro:31`).
- People signed up keep the meeting details of a hidden course and see "Kurs chwilowo niedostępny" (`get_my_course_signups`, migration `:803`; `src/components/courses/MySignups.astro:41`). Meeting details are shown nowhere else, so an abuse written there is visible only to people signed up.
- Text typed by residents passes `check_course_text` in SQL (`:129`) and the same rule in `src/lib/course-text.ts`.
- Operator actions have one precedent: `grant_coordinator` is a function with execute revoked from every client role, run in the SQL editor, with an append-only history table (`supabase/migrations/20260928120000_coordinator_role.sql:90`, `:164`; `README.md:154`).
- The Polish privacy notice is pinned by hash to the consent version (`src/lib/i18n/legal.test.ts:16`); the version is `2026-10-21` (`src/lib/consent.ts:7`). A signed-in resident whose latest consent is not the current version is sent to `/zgoda` for every path outside `CONSENT_GATE_EXEMPT` (`src/lib/consent.ts:19`). The gate asks once, however many versions the resident skipped.
- Consent versions are published expand-then-contract: a migration publishes, the app starts sending, a later migration retires the previous one (`supabase/migrations/20261025140000_signup_consent_latest_version.sql`).
- The footer of every page has one link, to `/prywatnosc` (`src/layouts/Layout.astro:79`). There is no rules page.
- The database has no scheduled jobs. The one daily task (the density snapshot) is refreshed lazily by the first caller of the day (`ensure_skills_density_fresh`, courses migration `:176`).
- `/kursy` and `/api/kursy` are already in `PROTECTED_ROUTES` (`src/middleware.ts:26`), so a new endpoint under `/api/kursy/` is protected without a change there.

Missing: any way to flag a course, any moderation state on a course, any operator function for content, the rules page, and the notice wording for reports.

## Desired End State

A resident who sees a course in "W okolicy", or holds a sign-up in "Moje zapisy", opens "Zgłoś", picks one of six reasons, optionally writes a note, and sends it. The row then reads "Zgłoszone". When the third resident reports the course, it disappears for neighbours and cannot be signed up for; its organiser sees "Ukryty do wyjaśnienia" with the reasons given. The operator lists reports in the SQL editor and runs one function to hide the course or one to restore it. A restored course stays visible whatever further reports arrive, until its organiser changes its text. A course the operator hid shows the reason to its organiser, who can correct it; people signed up no longer see its meeting details. `/zasady` is public, in three languages, and linked from the footer, the course form and the report form. `/prywatnosc` describes reports, and every resident passes `/zgoda` once for the new consent version.

Verification: the pgTAP suite `supabase/tests/content_reports_test.sql`, the unit tests, the smoke checks named below, and the staging walk at the end of Phase 4.

### Key Discoveries:

- `course_hidden_reason` is the single visibility definition, so two new reasons there hide a course everywhere at once: lists, sign-up, and the `available` flag of sign-ups (`20261021120000_neighbour_courses.sql:243`, `:714`, `:745`, `:837`).
- "Hidden until the operator decides" cannot be computed from the number of reports: reports cascade away when a reporter unregisters, and the course would reappear with no decision. The state is stored on the course.
- Adding columns to a function's result needs `drop function` and `create function`, which loses the owner and the grants set at `20261021120000_neighbour_courses.sql:857`–`:913`.
- The app on production parses `hidden_reason` with a closed enum (`src/lib/services/courses.ts:43`), so code older than this change fails to load `/kursy` for an organiser whose course carries a new reason.
- The limit of three open courses is counted in the app from `hiddenReason !== "expired"` (`MyCourses.astro:31`). With the moderation reasons checked first, an expired course under moderation would be miscounted, so the list returns `is_expired` explicitly.
- `/zasady` is linked from every footer, including the one on `/zgoda`, so it must be exempt from the consent gate (`src/lib/consent.ts:19`).
- `supabase/seed.sql:46` and `supabase/tests/signup_consent_test.sql` write the consent version as a literal.
- `supabase/tests/narrow_table_grants_test.sql` compares exact sets of client grants. The new tables grant nothing, so the suite needs no edit and must stay green.

## What We're NOT Doing

- No operator role, operator page or notification of new reports. The operator opens the SQL editor. Who reads reports during the pilot, and how fast, stays Open Roadmap Question 16.
- No action against a person: no ban, no limit on a resident whose courses were hidden, no penalty for a resident whose reports were dismissed.
- No reports on help requests. `content_reports.kind` accepts only `course`; S-24 widens the check and adds its own branch to the functions.
- No withdrawal of a report by its reporter, and no reply to the reporter about the decision.
- No appeal channel for the organiser beyond correcting the course and waiting for the operator.
- No "I accept the rules" field, on sign-up or on the course form. The consent sentence (`CONSENT_LABEL`) is not changed.
- No retirement of consent version `2026-10-21`. Production sends it until the promotion that carries this change, so retiring it is a contract migration for the promotion after that one.
- No scheduled job. Old reports are purged lazily.
- No link in `SiteHeader.astro`: the rules page is reached from the footer and from the forms.

## Implementation Approach

Database first, in one expand-only migration: a reports table, an append-only table of operator decisions, five nullable columns on `courses` that hold the moderation state, one client function to report, four operator functions, and the two new reasons in `course_hidden_reason`. Because that function is the single rule, the lists, the sign-up and the availability flag follow without their own conditions. Three read functions gain columns the pages need.

The rules page comes second, because the report form and the organiser's notice both link to it. Reporting in the app is third. The privacy notice and the switch of the consent version come last, so the version changes once, with the final wording, and the operator's instructions are written against the functions as built.

All four phases merge to `master` (staging) before the promotion. The default promotion carries S-24 as well (Open Roadmap Question 15); nothing in this plan depends on that.

## Critical Implementation Details

### Shared staging database and S-22

S-22 (`everyday-help-skills`) is implemented beside this change, and both push a migration to the one staging database before merging. `supabase db push` compares the remote history with the local files, so the branch that pushes second must contain the other's migration: rebase onto `master` after the other change merges, then push. Name this migration with the timestamp of the day it is written, later than `20261128120000_everyday_help_skills.sql`.

### Dropped functions lose owner and grants

`get_my_courses`, `get_nearby_courses` and `get_my_course_signups` are dropped and created again to add result columns. Each must get `owner to postgres`, `revoke execute … from public, anon` and `grant execute … to authenticated` again in the same migration, or signed-in residents lose `/kursy`. The pgTAP suite asserts all three.

### Lock order

`report_content` takes the course row lock first and the per-reporter advisory lock second, the order `sign_up_for_course` uses (`20261021120000_neighbour_courses.sql:736`, `:750`). The row lock makes the count of distinct reporters exact when two reports arrive together.

### Older code and the new reasons

Between `npx supabase db push` on production and the deploy of the promotion, the running code does not know `operator_hidden` and `reports_pending`. Nobody can report through that code, so the only way to produce them is the operator: do not hide or restore anything on production until the deploy is at 100%. The same holds after a Worker rollback; see "Migration Notes".

## Phase 1: Database: reports and moderation state

### Overview

One migration with the tables, the columns, the functions and the new consent version row, a pgTAP suite that pins every rule, and regenerated types. After this phase everything can be exercised from the SQL editor; the app is unchanged.

### Changes Required:

#### 1. Migration

**File**: `supabase/migrations/<timestamp>_content_reports.sql` (timestamp of the day it is written, after S-22's)

**Intent**: Store reports and operator decisions, hold a course's moderation state, and make the single visibility rule respect it. Expand only: two tables, five nullable columns, new functions, replaced bodies with unchanged arguments, one consent version row.

**Contract**:

Tables, both with RLS enabled, no policies and no client privileges:

- `content_reports`: `id`, `reporter_id` and `subject_id` (the item's author), both referencing `profiles (user_id)` with `on delete cascade`; `kind` (check: `course`); `item_id uuid` with no foreign key, so a report outlives its item; `reason` (check: the six slugs below); `note`; `item_snapshot jsonb` (`title`, `description`, and `meeting_details` only when the reporter held an active sign-up); `created_at`; `decision` (`upheld` or `dismissed`) and `decided_at`, both null or both set. Indexes for the open reports of an item, for a reporter's recent reports, and for `decided_at`.
- `content_moderation_events`: append-only, `id`, `kind`, `item_id`, `action` (`hide` or `restore`), `reason`, `note`, `occurred_at`. No account identifier of any kind.

Reason slugs, permanent once the migration reaches staging: `paid_or_advert`, `personal_data`, `offensive`, `unsafe`, `misleading`, `other`.

Columns on `courses`, all nullable: `content_changed_at`, `reports_hidden_at`, `reports_cleared_at`, `operator_hidden_at`, `operator_hidden_reason` (same check as `reason`).

Replaced bodies:

- `update_course`: sets `content_changed_at = now()` when the normalised title, description or meeting details differ from the stored ones. Duration, capacity, closing, reopening and renewing do not count as a change of text.
- `course_hidden_reason`: checks `operator_hidden` (`operator_hidden_at` set) and then `reports_pending` (`reports_hidden_at` set) before `closed`, so the organiser always sees a moderation state first. The rest of the order is unchanged.

Dropped and created again with added columns (existing columns unchanged):

- `get_my_courses`: adds `is_expired boolean`, `moderation_reasons text[]` (the distinct reasons of undecided reports while `reports_pending`, the operator's reason while `operator_hidden`, otherwise null) and `awaiting_review boolean` (operator-hidden and `content_changed_at` later than `operator_hidden_at`). It never returns a note, a reporter or a count of reports.
- `get_nearby_courses`: adds `reported boolean`, true when the caller reported the course's current text.
- `get_my_course_signups`: adds `reported boolean` and `moderation text` (`operator_hidden`, `reports_pending` or null, read from the columns, not from the first hidden reason); returns null `meeting_details` while the course is operator-hidden.

Client function, security definer, executable by `authenticated` only:

- `report_content(p_kind text, p_item_id uuid, p_reason text, p_note text) returns void`. In order: `not_authenticated`; `report_kind_invalid`; `report_reason_invalid`; the note through `check_course_text(p_note, 0, 300, 'report_note')`, which raises `report_note_invalid` or `report_note_contact`; `report_note_required` when the reason is `other` and the note is empty; refresh the density snapshot; lock the course row, `report_not_found` if absent; `report_own` for the organiser; `report_not_found` unless the caller sees the course (`course_visible_to`) or holds an active sign-up to a course that is not operator-hidden; the per-reporter advisory lock; `report_already_sent` when the caller has a report on this item created after the item's last change of text; `report_rate_limited` at five reports by the caller in the last 24 hours; insert the report with the snapshot. Then, if the course is not operator-hidden, not already pending and not protected, and three distinct residents hold undecided reports on it, set `reports_hidden_at = now()`. A course is protected while `reports_cleared_at` is set and `content_changed_at` is null or not later than it. Last, purge reports whose `decided_at` is older than 90 days.

Operator functions, security invoker, execute revoked from `public`, `anon` and `authenticated`, as `grant_coordinator`:

- `operator_list_content_reports()`: one row per stored report, undecided first: the report (id, reason, note, time, decision, snapshot, `reporter_id`, `subject_id`) and the item as it is now (current texts, or a state of `deleted`; `visible`, `reports_pending` or `operator_hidden`; whether the text changed after the report). Purges as above first.
- `operator_list_moderated_courses()`: one row per course with `reports_hidden_at` or `operator_hidden_at` set, including courses with no report left: current texts, state, the operator's reason, when it was hidden, `edited_since_hidden`, undecided reports, active sign-ups.
- `operator_hide_content(p_kind text, p_item_id uuid, p_reason text, p_note text)`: sets `operator_hidden_at` and `operator_hidden_reason`, clears `reports_hidden_at`, marks the item's undecided reports `upheld`, appends a `hide` event. Works with no report at all.
- `operator_restore_content(p_kind text, p_item_id uuid, p_note text)`: clears `operator_hidden_at`, `operator_hidden_reason` and `reports_hidden_at`, sets `reports_cleared_at = now()`, marks the item's undecided reports `dismissed`, appends a `restore` event. On a visible course with one or two reports it dismisses them and protects the course.
- Both require a non-empty note and a known kind. For an item that no longer exists they decide its reports, append the event and raise the notice `item_deleted`. With nothing to decide and nothing hidden, `operator_restore_content` raises the notice `nothing_to_decide` and appends nothing.

Consent: `insert into public.consent_versions (version)` with the date Phase 1 is written, `YYYY-MM-DD`. No version is retired.

Owners and privileges for every new and recreated function, in the style of `20261021120000_neighbour_courses.sql:857`.

#### 2. Database tests

**File**: `supabase/tests/content_reports_test.sql` (new)

**Intent**: Pin every rule of the migration, with the fixture helpers of `supabase/tests/neighbour_courses_test.sql` (residents placed by square, aged accounts, a square above k = 5).

**Contract**: cases for

- privileges: no client privilege on either table; `report_content` executable by `authenticated` and not `anon`; no operator function and no helper executable by `anon` or `authenticated`; owner and grants of the three recreated functions;
- validation: unknown kind, unknown reason, note too long, note with a phone number, `other` without a note;
- who may report: a neighbour who sees the course; a resident two squares away (`report_not_found`); the organiser (`report_own`); a resident signed up to a closed course; a missing id;
- once per text: a second report is refused; after the organiser edits the description it is accepted; changing only the capacity does not reopen it;
- the daily limit: the sixth report in 24 hours is refused; a report older than 24 hours does not count;
- the threshold: after two reports the course is listed and can be signed up for; the third hides it from the fourth neighbour's list, refuses a sign-up, and gives the organiser `reports_pending` with the distinct reasons and no note;
- the state holds: a reporter unregisters and the course stays hidden;
- restore: the course is listed again; three new reporters do not hide it; after an edit three reports hide it again;
- operator hide: hidden for everyone; the organiser gets `operator_hidden` and the reason; a sign-up gets null meeting details and `moderation = 'operator_hidden'`; undecided reports become `upheld`; an edit sets `awaiting_review`; a paused organiser still gets `operator_hidden` first;
- pending for sign-ups: meeting details stay and `moderation = 'reports_pending'`;
- the snapshot: it holds the text of the moment of the report after an edit; it holds meeting details only for a reporter who was signed up; it survives the deletion of the course, and both operator functions then raise `item_deleted`;
- events: one row per decision, none for `nothing_to_decide`;
- the purge: a report decided 91 days ago is gone after the next call; one decided 89 days ago and an undecided one stay;
- the open-course limit: a course under moderation still counts toward three.

#### 3. Erasure and consent tests

**Files**: `supabase/tests/unregister_and_erase_test.sql`, `supabase/tests/signup_consent_test.sql`

**Intent**: Prove that unregistering erases reports on both sides, and keep the consent suite true now that two versions are unretired.

**Contract**: in the erasure suite, R holds a report on O's course and O holds a report on R's course; after R unregisters both are gone and a report between two other residents remains; `plan()` grows accordingly. In the consent suite, the sign-up cases that mean "the version the app sends" use the new version, `2026-10-21` keeps the "previous, still accepted" case, and the description of the retired-versions assertion says that `2026-10-21` waits for a later migration.

#### 4. Generated types and seed

**Files**: `src/db/database.types.ts`, `supabase/seed.sql`

**Intent**: Regenerate types with `npm run db:types`; make the demo residents consent to the new version so a local sign-in as one of them does not land on `/zgoda`.

**Contract**: the type diff is the two tables, the five columns, the five new functions and the added result columns. `supabase/seed.sql:46` carries the new version.

### Success Criteria:

#### Automated Verification:

- The migration applies on a clean database: `npx supabase db reset`
- Database suites pass, including the new one and the unchanged grants suite: `npm run test:db`
- Types are current: `npm run db:types` leaves no diff after the commit
- Type checking passes with the app unchanged: `npx astro check`
- Linting passes: `npm run lint`

#### Manual Verification:

- In local Studio, `select * from public.operator_list_content_reports();` runs as the SQL editor's role and returns no rows on a fresh database
- A report sent with `report_content` from a test resident's session appears in that list with the snapshot
- The migration is pushed to staging and S-22's branch state was checked first: `npm run db:push:staging -- --dry-run`, then `npm run db:push:staging`

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase. Phase blocks use plain bullets — the corresponding `- [ ]` checkboxes for these items live in the `## Progress` section at the bottom of the plan.

---

## Phase 2: Community rules page

### Overview

A public page `/zasady` in three languages, linked from the footer and the course form, reachable by a resident who has not yet accepted the current consent.

### Changes Required:

#### 1. Rules catalogue

**File**: `src/lib/i18n/messages/rules.ts` (new)

**Intent**: The text of the rules page, Polish as the shape, `en` and `uk` typed as it. The Ukrainian text waits for a native reader (Open Roadmap Question 13), as in every catalogue.

**Contract**: page title, meta description, heading, and four sections:

- the rules, one per report reason so a report always points at a rule: help and courses are free, with no paid services, advertising or collections; no personal data in titles and descriptions (no name, address, phone or email; place and time go in the meeting details only); respect, with no insults, discrimination or harassment; only what is safe and lawful; a listing says what it is and does not mislead;
- meeting a stranger safely: meet first in a public place; tell someone close where you go and when you will be back; do not hand over money or documents; do not go alone to a stranger's home or invite one in at a first meeting; leave when something worries you; in an emergency call 112;
- reporting: where the button is, that the operator reads reports, that three reports hide an item until the operator decides, that the organiser never learns who reported;
- what the operator does: hides or restores an item, and what an organiser can do with a hidden course.

No rule names a person, and the page shows no contact address (the notice still says the controller's details come before the pilot).

#### 2. Rules page

**File**: `src/pages/zasady.astro` (new)

**Intent**: Render the catalogue in `PageShell`, like `/prywatnosc`.

**Contract**: public route, not in `PROTECTED_ROUTES`; `Cache-Control: private`, because the page passes the auth middleware (`context/foundation/lessons.md`); section headings with stable ids so other pages can link to "meeting safely".

#### 3. Consent gate

**Files**: `src/lib/consent.ts`, `src/lib/consent.test.ts`

**Intent**: A signed-in resident without the current consent can still open the rules from the footer of `/zgoda`.

**Contract**: `/zasady` joins `CONSENT_GATE_EXEMPT`; the exempt test lists it and the gated test lists a look-alike (`/zasadyx`).

#### 4. Footer and course form

**Files**: `src/layouts/Layout.astro`, `src/lib/i18n/messages/common.ts`, `src/components/courses/CourseForm.astro`, `src/lib/i18n/messages/courses.ts`

**Intent**: Make the rules one click away from every page and from the place where content is written.

**Contract**: a second footer link, `footer.rules`, beside the privacy link, with the same 44 px target; one sentence with a link to `/zasady` under the description hint of the course form, in both create and edit modes.

#### 5. Smoke test

**File**: `scripts/smoke.mjs`

**Intent**: Keep the page public and uncached by shared proxies.

**Contract**: "rules page renders" for an anonymous request (200, `Cache-Control` contains `private`, body contains `112`); the landing page body contains `href="/zasady"`; under the language checks, the page reads in English with the cookie set. All three are read-only, so they also run under `SMOKE_READONLY=1`.

### Success Criteria:

#### Automated Verification:

- Unit tests pass, including the catalogue test for `rules.ts` and the consent gate test: `npm run test:unit`
- Type checking passes: `npx astro check`
- Linting passes: `npm run lint`
- The build passes: `npm run build`
- Smoke passes against the preview with `ENABLED_LOCALES=pl,en,uk`: `npm run smoke`

#### Manual Verification:

- `/zasady` reads well in Polish, English and Ukrainian at phone width and at computer width, with no line over the page's measure
- The footer shows both links on the landing page, `/mapa`, `/kursy` and `/zgoda`
- A resident held at `/zgoda` can open `/zasady` and come back
- The owner has read the Polish rules and accepts the wording

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase.

---

## Phase 3: Reporting in the app

### Overview

The report form in the two places a resident reads a course, the endpoint behind it, and the moderation states shown to the organiser and to people signed up.

### Changes Required:

#### 1. Reasons and the note rule

**Files**: `src/lib/report-reasons.ts` (new), `src/lib/report-reasons.test.ts` (new), `src/lib/course-text.ts`, `src/lib/course-text.test.ts`

**Intent**: One list of reason slugs for the form, the validation and the catalogue, checked against the migration; the note follows the course text rule so the SQL and TypeScript copies stay one rule.

**Contract**: `REPORT_REASONS` in the order of the form, with `other` last, and a `ReportReason` type; relative imports only. The test reads the migration file and fails when its check constraint, the list and the keys of the catalogue's `reasons` differ, as `taxonomy.test.ts` does for skills. The note is the course text rule with bounds 0–300 and the codes `report_note_invalid` and `report_note_contact`, the ones `check_course_text` raises for the field `report_note`.

#### 2. Reports catalogue

**File**: `src/lib/i18n/messages/reports.ts` (new)

**Intent**: Everything about reporting that S-24 will reuse: the form, the six reason labels, the messages for every code `report_content` raises, the success notice.

**Contract**: keys `form`, `reasons`, `errors`, `notices`. Polish reason labels: "Płatna usługa lub reklama", "Dane osobowe lub kontakt w treści", "Treść obraźliwa lub nękanie", "Niebezpieczne lub niezgodne z prawem", "To nie jest kurs albo wprowadza w błąd", "Inny powód". The form hint says that only the operator reads the note, that the organiser never learns who reported, and that "Inny powód" needs a note. `errors` has one key per code plus `invalid_form` and `generic`.

#### 3. Types, validation and service

**Files**: `src/types.ts`, `src/lib/validation/reports.ts` (new), `src/lib/services/reports.ts` (new), `src/lib/services/courses.ts`

**Intent**: Parse the report form with zod, call `report_content`, and carry the new columns of the three course lists to the page.

**Contract**: `parseReportForm(form, locale)` returns the course id, the reason and the normalised note, or a message in the request's language; it refuses `other` without a note before the database does. `reportContent(supabase, { kind, itemId, reason, note }, locale)` returns the `Result` shape of the course service and never logs its input. `CourseHiddenReason` gains `operator_hidden` and `reports_pending`, and the zod enum at `src/lib/services/courses.ts:43` with it; `MyCourseDTO` gains `isExpired`, `moderationReasons` and `awaitingReview`; `NearbyCourseDTO` gains `reported`; `MyCourseSignupDTO` gains `reported` and `moderation`.

#### 4. Endpoint

**File**: `src/pages/api/kursy/zglos.ts` (new)

**Intent**: The form POST, in the shape of `src/pages/api/kursy/zapisz.ts`.

**Contract**: `POST` only; an anonymous caller is redirected to `/auth/signin`; a failure goes back to `/kursy` through the flash cookie, never the URL; success redirects to `/kursy?zgloszono=1`.

#### 5. Report form

**Files**: `src/components/courses/ReportForm.astro` (new), `src/components/courses/NearbyCourses.astro`, `src/components/courses/MySignups.astro`

**Intent**: A resident can report from the row they are reading, without JavaScript.

**Contract**: a `<details>` whose summary is "Zgłoś", holding a reason `<select>` (required), a note `<textarea>` (`maxlength` 300), the hint, a link to `/zasady` and the submit button; ids unique per course. Where `reported` is true the row shows "Zgłoszone" and no form. In "Moje zapisy" the form is absent while the course is operator-hidden.

#### 6. Moderation states on the page

**Files**: `src/components/courses/MyCourses.astro`, `src/components/courses/MySignups.astro`, `src/pages/kursy.astro`, `src/lib/services/courses.ts`, `src/lib/i18n/messages/courses.ts`

**Intent**: The organiser sees that a course is hidden and why, and what to do; people signed up see which stage the course is in.

**Contract**:

- "Moje kursy": `reports_pending` reads as hidden until the operator decides, with the reasons given by neighbours; `operator_hidden` reads as hidden by the operator, with the reason, a link to `/zasady` and the instruction to correct the course; with `awaitingReview` it reads as corrected and waiting for the operator. Both use the attention tone. The count of open courses uses `isExpired`, not the hidden reason. Edit, close, renew and delete stay available.
- "Moje zapisy": `reports_pending` shows a notice that the course was reported and waits for the operator, with the meeting details as before; `operator_hidden` shows a notice that the operator hid the course for breaking the rules, and no meeting block. Withdrawing stays available in both.
- `/kursy` shows the notice for `?zgloszono`.
- Reason labels come from the reports catalogue; the new course strings exist in all three languages.

#### 7. Smoke test

**File**: `scripts/smoke.mjs`

**Intent**: The new endpoint refuses anonymous callers the way the other course endpoints do.

**Contract**: "course report redirects anonymous user": `POST /api/kursy/zglos` with a nil id and a valid reason gives 302 to `/auth/signin`.

### Success Criteria:

#### Automated Verification:

- Unit tests pass, including the reason list against the migration and the note rule: `npm run test:unit`
- Type checking passes: `npx astro check`
- Linting passes: `npm run lint`
- The build passes: `npm run build`
- Database suites still pass: `npm run test:db`
- Smoke passes against the preview: `npm run smoke`

#### Manual Verification:

- Locally, with four eligible test residents in one visible square, a neighbour reports a course and the row reads "Zgłoszone"
- The third report removes the course from the fourth neighbour's list, and the organiser sees the pending state with the reasons and no note
- A resident signed up reports from "Moje zapisy", and keeps the meeting details while the course is pending
- After `operator_hide_content` in Studio the organiser sees the reason and the link to the rules, the sign-up loses the meeting details, and an edit by the organiser shows "corrected, waiting"
- After `operator_restore_content` the course is back, and three further reports do not hide it
- "Inny powód" with an empty note, a note with a phone number, and a sixth report in a day each show their own message
- The form and every state read correctly in English and Ukrainian, at phone width

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful before proceeding to the next phase.

---

## Phase 4: Privacy notice, consent version and operator instructions

### Overview

The notice describes reports, the app starts sending the consent version published in Phase 1, the operator gets written instructions, and the group plan is corrected. The slice ends with the staging walk.

### Changes Required:

#### 1. Privacy notice

**Files**: `src/lib/i18n/messages/legal.ts`, `src/components/legal/PrivacyNotice.astro`

**Intent**: Say what a report stores, who reads it, what the organiser learns, and how long it is kept. Polish is binding; English and Ukrainian are courtesy translations of the same paragraphs.

**Contract**: in `pl.privacy`, with the same keys in `en` and `uk`:

- `data.items` gains an item: reports you send (the course, the reason, the optional note, the time, and a copy of the course's title and description at that moment, with the meeting details if you were signed up);
- `purpose.items` gains an item: reports of content that breaks the community rules, read by the operator;
- a new paragraph `purpose.reports`: only the operator reads a report; the organiser never learns who reported and never sees the note, only that the course is hidden and the reason from the list; a course reported by three people is hidden until the operator decides; when your course is reported, a copy of its texts stays in the report even if you change or delete the course;
- `retention.body` adds reports you sent and reports about your courses to what deleting the account erases at once;
- a new paragraph `retention.reports`: a report is erased 90 days after the operator's decision, and earlier when the reporter or the organiser deletes their account;
- `retention.audit` adds the operator's decisions on reported content (the item's identifier, the reason, the time and the operator's note), with no identifier of the reporter or the organiser.

`PrivacyNotice.astro` renders the two new paragraphs in their sections.

#### 2. Consent version

**Files**: `src/lib/consent.ts`, `src/lib/i18n/legal.test.ts`

**Intent**: Tie the new wording to the version published by the Phase 1 migration.

**Contract**: `CURRENT_CONSENT_VERSION` becomes the Phase 1 version. `WORDING` in `legal.test.ts` keeps the entry for `2026-10-21` and gains one for the new version: a new `notice` hash, and the `consent` hash unchanged, because `CONSENT_LABEL` is not edited. The migration must be on a database before code with the new constant talks to it: staging since Phase 1, production right before the promotion merges.

#### 3. Operator instructions

**Files**: `README.md`, `CLAUDE.md`

**Intent**: The operator can decide a report without reading the migration.

**Contract**: a README section "Content reports" after "Coordinator role": the two list queries, the hide and restore calls with example notes, the meaning of `item_deleted` and `nothing_to_decide`, the rule never to edit `content_reports` or the moderation columns by hand, the history query, and that a decision on production is a production data change made only by the operator, never between a migration push and the end of the deploy. `CLAUDE.md` adds hiding or restoring reported content on production to the human-only list, and `/zasady` and the reports catalogue where it lists routes and conventions.

#### 4. Group plan and roadmap

**Files**: `context/foundation/neighbour-help-plan.md`, `context/foundation/roadmap.md`

**Intent**: The group plan says the slice's plan wins and the file is corrected.

**Contract**: the S-23 section of the group plan names the operator functions, the report form in "Moje zapisy", the copy of the text, the 90 days, the protection after a restore, and "once per text" in place of "one report per resident per item"; the consent rule notes that slices promoted together may each publish a version, since the gate asks once. In the roadmap, the first two Unknowns of S-23 are struck through with their resolution; the third stays (Open Roadmap Question 16).

### Success Criteria:

#### Automated Verification:

- Unit tests pass, including the pinned hashes for the new version: `npm run test:unit`
- Type checking passes: `npx astro check`
- Linting passes: `npm run lint`
- The build passes: `npm run build`
- Database suites pass: `npm run test:db`
- Smoke passes against the preview, including "privacy notice reads in English and keeps the Polish original": `npm run smoke`
- The course-material guard passes: `scripts/check-no-course-material.sh`

#### Manual Verification:

- The owner has read the new Polish paragraphs of `/prywatnosc` and accepts them
- `/prywatnosc` shows the new version date, and the translations show the Polish original below
- On staging, an existing test account is sent to `/zgoda` once after the merge and then works as before; a new account created with the Admin API carries the new `consent_version`
- Staging walk: three residents report one course; it disappears for a fourth neighbour; the organiser sees why; the operator restores it from the hosted SQL editor by following the README only
- Staging walk: the operator hides a course; the organiser corrects it; the operator sees it as corrected and restores it
- The staging walk is repeated in English and Ukrainian for the form and the states, at phone width and at computer width

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation from the human that the manual testing was successful. The promotion to production is a separate step (see "Migration Notes").

---

## Testing Strategy

### Unit Tests:

- The reason list equals the migration's check constraint and the catalogue's `reasons` keys
- The note rule: empty is "not given", 300 characters pass and 301 fail, a phone number and an email are refused, a date passes
- `catalogues.test.ts` covers `rules.ts` and `reports.ts` without a change: same keys, no empty string, same placeholders
- The consent gate exempts `/zasady` and gates `/zasadyx`
- `legal.test.ts` pins the notice and the consent sentence of the new version

### Integration Tests:

- `supabase/tests/content_reports_test.sql`: every rule listed in Phase 1
- `supabase/tests/unregister_and_erase_test.sql`: reports erased on both sides
- `supabase/tests/neighbour_courses_test.sql` and `narrow_table_grants_test.sql` stay green unchanged, which proves the recreated functions kept their behaviour and no client grant appeared
- Smoke: `/zasady` public and private-cached, the footer link, the English page, the report endpoint for an anonymous caller

### Manual Testing Steps:

1. Local: four eligible residents in one visible square; walk reporting, the threshold, the pending state and both operator decisions from Studio.
2. Local: the error messages for an empty note under "Inny powód", a contact in the note, a second report of the same text, the sixth report in a day.
3. Staging: the consent gate after the merge of Phase 4.
4. Staging: the two walks of Phase 4 in three languages and two widths, with the operator working from the README alone.

## Performance Considerations

`course_hidden_reason` gains two column tests and no query, so the neighbours' list costs what it did. `get_nearby_courses` adds one indexed existence test per listed course, and `get_my_courses` one small aggregate per own course (at most 20). `report_content` does one row lock, two indexed counts and one indexed delete. None of this touches the crisis path or its 3-second target.

## Migration Notes

- Expand only. Code on production before the promotion keeps working: it ignores the added result columns, and the new hidden reasons cannot appear until someone reports or the operator acts.
- Order for the migration: `npm run db:push:staging` before the Phase 1 PR merges; `npx supabase migration list --linked` and `npx supabase db push` on production right before the promotion PR merges; read-only smoke after the deploy reaches 100%.
- The promotion sends every resident through `/zgoda` once. If S-24 is promoted in the same PR with its own consent version, the gate still asks once.
- Consent version `2026-10-21` stays unretired. Retiring it is a contract migration for the promotion after the one that ships this change.
- Rollback of the Worker does not undo the migration. Before rolling back, restore every course listed by `operator_list_moderated_courses()`, or its organiser's `/kursy` fails to load on the older code. Residents who already accepted the new consent version are asked again by the older code, since it expects `2026-10-21`; the next promotion ends that.
- The reason slugs are permanent once the migration reaches staging.

## References

- Group plan: `context/foundation/neighbour-help-plan.md` (sections "What the slices reuse", "Rules for every slice", "S-23")
- Roadmap: `context/foundation/roadmap.md` (S-23; Open Roadmap Questions 15 and 16)
- Courses migration: `supabase/migrations/20261021120000_neighbour_courses.sql:129` (`check_course_text`), `:243` (`course_hidden_reason`), `:272` (`course_visible_to`), `:857` (owners and grants)
- Operator pattern: `supabase/migrations/20260928120000_coordinator_role.sql:90`, `README.md:154`
- Consent publishing: `supabase/migrations/20261025140000_signup_consent_latest_version.sql`, `src/lib/consent.ts:7`, `src/lib/i18n/legal.test.ts:16`
- Course endpoint and page pattern: `src/pages/api/kursy/zapisz.ts`, `src/pages/kursy.astro:22`
- Sibling plan: `context/changes/everyday-help-skills/plan.md`
- Lessons: `context/foundation/lessons.md` (public cache headers; production code lags `master`)

## Progress

> Convention: `- [ ]` pending, `- [x]` done. Append ` — <commit sha>` when a step lands. Do not rename step titles. See `references/progress-format.md`.

### Phase 1: Database: reports and moderation state

#### Automated

- [x] 1.1 The migration applies on a clean database: `npx supabase db reset` — 056f213
- [x] 1.2 Database suites pass, including the new one and the unchanged grants suite: `npm run test:db` — 056f213
- [x] 1.3 Types are current: `npm run db:types` leaves no diff after the commit — 056f213
- [x] 1.4 Type checking passes with the app unchanged: `npx astro check` — 056f213
- [x] 1.5 Linting passes: `npm run lint` — 056f213

#### Manual

- [x] 1.6 In local Studio, `operator_list_content_reports()` runs as the SQL editor's role and returns no rows on a fresh database — 056f213
- [x] 1.7 A report sent with `report_content` from a test resident's session appears in that list with the snapshot — 056f213
- [x] 1.8 The migration is pushed to staging and S-22's branch state was checked first — 056f213

### Phase 2: Community rules page

#### Automated

- [x] 2.1 Unit tests pass, including the catalogue test for `rules.ts` and the consent gate test: `npm run test:unit` — 9432e1b
- [x] 2.2 Type checking passes: `npx astro check` — 9432e1b
- [x] 2.3 Linting passes: `npm run lint` — 9432e1b
- [x] 2.4 The build passes: `npm run build` — 9432e1b
- [x] 2.5 Smoke passes against the preview with `ENABLED_LOCALES=pl,en,uk`: `npm run smoke` — 9432e1b

#### Manual

- [x] 2.6 `/zasady` reads well in Polish, English and Ukrainian at phone width and at computer width — 9432e1b
- [x] 2.7 The footer shows both links on the landing page, `/mapa`, `/kursy` and `/zgoda` — 9432e1b
- [x] 2.8 A resident held at `/zgoda` can open `/zasady` and come back — 9432e1b
- [x] 2.9 The owner has read the Polish rules and accepts the wording — 9432e1b

### Phase 3: Reporting in the app

#### Automated

- [x] 3.1 Unit tests pass, including the reason list against the migration and the note rule: `npm run test:unit` — 6625187
- [x] 3.2 Type checking passes: `npx astro check` — 6625187
- [x] 3.3 Linting passes: `npm run lint` — 6625187
- [x] 3.4 The build passes: `npm run build` — 6625187
- [x] 3.5 Database suites still pass: `npm run test:db` — 6625187
- [x] 3.6 Smoke passes against the preview: `npm run smoke` — 6625187

#### Manual

- [x] 3.7 Locally, a neighbour reports a course and the row reads "Zgłoszone" — 6625187
- [x] 3.8 The third report removes the course from the fourth neighbour's list, and the organiser sees the pending state with the reasons and no note — 6625187
- [x] 3.9 A resident signed up reports from "Moje zapisy", and keeps the meeting details while the course is pending — 6625187
- [x] 3.10 After `operator_hide_content` the organiser sees the reason and the link to the rules, the sign-up loses the meeting details, and an edit shows "corrected, waiting" — 6625187
- [x] 3.11 After `operator_restore_content` the course is back, and three further reports do not hide it — 6625187
- [x] 3.12 "Inny powód" with an empty note, a note with a phone number, and a sixth report in a day each show their own message — 6625187
- [x] 3.13 The form and every state read correctly in English and Ukrainian, at phone width — 6625187

### Phase 4: Privacy notice, consent version and operator instructions

#### Automated

- [x] 4.1 Unit tests pass, including the pinned hashes for the new version: `npm run test:unit` — 9c44cae
- [x] 4.2 Type checking passes: `npx astro check` — 9c44cae
- [x] 4.3 Linting passes: `npm run lint` — 9c44cae
- [x] 4.4 The build passes: `npm run build` — 9c44cae
- [x] 4.5 Database suites pass: `npm run test:db` — 9c44cae
- [x] 4.6 Smoke passes against the preview, including the privacy notice check: `npm run smoke` — 9c44cae
- [x] 4.7 The course-material guard passes: `scripts/check-no-course-material.sh` — 9c44cae

#### Manual

- [x] 4.8 The owner has read the new Polish paragraphs of `/prywatnosc` and accepts them — 9c44cae
- [x] 4.9 `/prywatnosc` shows the new version date, and the translations show the Polish original below — 9c44cae
- [x] 4.10 On staging, an existing test account is sent to `/zgoda` once after the merge; a new Admin API account carries the new `consent_version` — 9c44cae
- [x] 4.11 Staging walk: three residents report one course; it disappears for a fourth neighbour; the organiser sees why; the operator restores it by following the README only — 9c44cae
- [x] 4.12 Staging walk: the operator hides a course; the organiser corrects it; the operator sees it as corrected and restores it — 9c44cae
- [x] 4.13 The staging walk is repeated in English and Ukrainian, at phone width and at computer width — 9c44cae
