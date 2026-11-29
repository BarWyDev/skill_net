# Content Reports and Community Rules — Plan Brief

> Full plan: `context/changes/content-reports-and-rules/plan.md`
> Group plan: `context/foundation/neighbour-help-plan.md` (S-23 section)

## What & Why

Roadmap S-23 (FR-023). A resident can report a neighbour course that breaks the community rules, a course reported by three residents is hidden until the operator decides, and the operator hides or restores it. The rules, with advice on meeting a stranger safely, become a public page. It ships before help requests (S-24), because a request is the first content written by a person who may be vulnerable.

## Starting Point

Courses already have one function that says why a course is hidden and one that decides who sees it; every list and the sign-up call them. There is no way to flag a course, no moderation state, and no rules page. Operator actions have one precedent: the coordinator role, granted by a function that only the Supabase SQL editor can run.

## Desired End State

A resident opens "Zgłoś" on a course in "W okolicy" or "Moje zapisy", picks one of six reasons and sends it. The third report hides the course; its organiser sees that it is hidden and the reasons, never who reported. The operator lists reports in the SQL editor and hides or restores with one call. `/zasady` is linked from every footer, and `/prywatnosc` describes reports under a new consent version.

## Key Decisions Made

| Decision                       | Choice                                                                   | Why (1 sentence)                                                                               | Source     |
| ------------------------------ | ------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------- | ---------- |
| Where the operator works       | Supabase SQL editor, functions no client can call                        | No new role or page with personal data; the coordinator role already works this way.           | Plan       |
| Threshold                      | Three distinct residents with undecided reports                          | Two neighbours in a quarrel cannot silence a third.                                            | Plan       |
| Reasons                        | Five that mirror the rules, plus "other" with a required note            | Every report points at a rule, and no real breach is left without a button.                    | Plan       |
| Limit per resident             | Five reports per rolling 24 hours                                        | Enough for an honest resident, too few to add a vote to every course nearby.                   | Plan       |
| Consent                        | Sentence unchanged; notice changes; new consent version; rules are info  | A report is a safeguard of purposes the sentence already names, as with courses in S-17.       | Plan       |
| After a restore                | Protected from hiding by reports until the organiser changes the text    | A group cannot hide a course again and again, yet a swapped text is still caught.              | Plan       |
| After the operator hides       | Organiser edits or deletes; an edit flags it; only the operator restores | It gives a way to repair without a chat, and one changed character cannot undo a decision.     | Plan       |
| People signed up               | Details stay while pending, vanish once the operator hides               | False reports do not break up a meeting; a confirmed breach does not lead people to the place. | Plan       |
| Evidence                       | A report keeps a copy of the text and outlives the course                | The operator judges what the neighbour saw, even after an edit or a deletion.                  | Plan       |
| Retention                      | Erased 90 days after the decision; the decision stays with no account id | Matches a course's 90 days and keeps no open-ended record of who complained about whom.        | Plan       |
| Where the state lives          | Columns on the course, two new reasons in `course_hidden_reason`         | A count of reports would undo itself when a reporter unregisters.                              | Plan       |
| How often one resident reports | Once per text of a course; again after the organiser changes it          | In an area with five viewers nobody else could catch a swapped text.                           | Plan       |
| Report form in "Moje zapisy"   | Yes, as well as "W okolicy"                                              | Only people signed up see the meeting details.                                                 | Plan       |
| Reports on help requests       | Not here; S-24 adds the kind                                             | Requests do not exist yet.                                                                     | Group plan |

## Scope

**In scope:**

- One expand-only migration: reports, operator decisions, moderation columns, `report_content`, four operator functions, a new consent version row
- A pgTAP suite for every rule; erasure and consent suites extended
- `/zasady` in three languages, footer link, consent-gate exemption
- Report form, endpoint, and the hidden states for the organiser and for people signed up
- Privacy notice paragraphs, consent version switch, operator instructions in the README, group plan corrected

**Out of scope:**

- An operator role, page or notification
- Banning or limiting a resident
- Withdrawing a report, replies to the reporter, an appeal channel
- Retiring consent version `2026-10-21` (a later contract migration)
- Help requests, and everything else in S-24 to S-27

## Architecture / Approach

The moderation state is five nullable columns on `courses`. `course_hidden_reason` checks them first, so the neighbours' list, the sign-up and the sign-ups' availability follow with no conditions of their own. `report_content` is the one client entry: it checks who may report, the once-per-text rule and the daily limit, stores a copy of the text, and sets the pending state at the third distinct reporter unless the course is protected. Operator functions decide all undecided reports of an item at once and append an event with no account identifier. Old reports are purged lazily, since the database has no scheduled jobs.

## Phases at a Glance

| Phase                                             | What it delivers                                                 | Key risk                                                                    |
| ------------------------------------------------- | ---------------------------------------------------------------- | --------------------------------------------------------------------------- |
| 1. Database: reports and moderation state         | Migration, pgTAP suite, types; usable from the SQL editor        | Three recreated functions lose owner and grants unless set again            |
| 2. Community rules page                           | `/zasady`, footer link, gate exemption, smoke                    | Wording needs the owner's read; Ukrainian not yet proofread                 |
| 3. Reporting in the app                           | Form in two sections, endpoint, hidden states in three languages | A note or a reporter leaking to the organiser; pinned by tests on the lists |
| 4. Privacy notice, consent, operator instructions | Notice paragraphs, version switch, README, staging walk          | Every resident passes `/zgoda` once; version must be on the database first  |

**Prerequisites:** PR #162 merged to `master`; the local Supabase running; `.staging-db-url` in the worktree; four eligible test residents in one visible square on staging; the branch that pushes its migration to staging second (this one or S-22's) rebased onto the other.
**Estimated effort:** three to four sessions, four phases, one promotion with a new consent version.

## Open Risks & Assumptions

- Nobody is notified of a report. Until Open Roadmap Question 16 is answered, a hidden course waits for the owner to look.
- Code older than this change cannot read the two new hidden reasons, so the operator must not decide anything on production between the migration push and the end of the deploy, and must restore moderated courses before a Worker rollback.
- An organiser can still delete a hidden course and add a similar one; the report with its copy remains, but the operator acts on items, not people.
- Promoted alone, this change costs residents one pass through `/zgoda`, and S-24 another. Promoted together they cost one (Open Roadmap Question 15).
- The reason slugs are permanent once the migration reaches staging.
- The staging database is shared with S-22's branch.

## Success Criteria (Summary)

- Three residents report a course on staging; it disappears for neighbours, and the organiser sees why without learning who.
- The operator restores or hides it from the SQL editor by following the README alone, and a restored course is not hidden again by the same campaign.
- Anyone, signed in or not, can read the rules and the safety advice in three languages.
