---
change_id: content-reports-and-rules
title: "Report a course; operator hides or restores; community rules page"
status: archived
created: 2026-11-28
updated: 2026-11-29
archived_at: 2026-11-29T16:59:09Z
---

## Notes

Roadmap S-23 (FR-023). Plan: `plan.md`, brief: `plan-brief.md`. Group plan: `context/foundation/neighbour-help-plan.md`.

Decisions taken with the owner on 2026-11-28:

- The operator reads and decides reports in the Supabase SQL editor, through functions no client can call, as with the coordinator role. No operator role, no operator page, no notification.
- Three distinct residents with undecided reports hide a course until the operator decides.
- Six reasons: paid service or advertising, personal data or contact in the text, offensive content or harassment, unsafe or unlawful, not a course or misleading, other (a note is then required).
- Five reports per resident per rolling 24 hours.
- The consent sentence stays as it is. The privacy notice changes, so a new consent version is published. The community rules are information only, with no "I accept" field.
- A restored course is protected from hiding by reports until its organiser changes its text.
- A course hidden by the operator can be edited or deleted by its organiser; an edit marks it as corrected for the operator, and only the operator restores it.
- People signed up to a hidden course keep the meeting details while the operator has not decided, and lose them once the operator hides the course.
- A report keeps a copy of the reported text, and outlives the course.
- A report is erased 90 days after the operator's decision; the decision itself stays as an audit record with no account identifier.

Decided in planning, from the code: a resident reports a given text of a course once and may report again after the organiser changes it; the report form is also in "Moje zapisy", because only people signed up see the meeting details; the organiser sees the reasons, never a note or a count; a hidden course still counts toward the limit of three open courses; the operator acts on items, not on people.

Follow-up outside this change: retire consent version `2026-10-21` with a contract migration in the promotion after the one that ships this change.

The roadmap entry for S-23 lives on the branch of PR #162 (`docs/neighbour-help-roadmap`), which is not merged yet. Start the implementation branch from `master` once #162 is merged. S-22 (`everyday-help-skills`) runs beside this change and shares the staging database; see "Critical Implementation Details" in the plan.
