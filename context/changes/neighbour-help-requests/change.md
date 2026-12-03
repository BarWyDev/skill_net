---
change_id: neighbour-help-requests
title: "Help requests matched to skills; offers and hand-over of details"
status: implementing
created: 2026-11-29
updated: 2026-11-29
---

## Notes

Roadmap S-24 (FR-024). Plan: `plan.md`, brief: `plan-brief.md`. Group plan: `context/foundation/neighbour-help-plan.md`.

Decisions taken with the owner on 2026-11-29:

- Only eligible neighbours who hold the request's skill see it; this holds for everyday skills too.
- The person asking sees of an offer: the skill level when the skill has one, the account age as a band, and an optional note of up to 200 characters from the helper.
- Pausing does not hide a resident's requests or offers.
- The details handed to accepted helpers may hold a phone number or an email; the description and the note may not.
- One details text per request; each acceptance is a separate act, with the text shown beside it.
- Both sides can undo an acceptance: the helper resigns, the person asking takes it back.
- A request stays open for new offers after an acceptance, until it is closed or expires; neighbours see no mark that someone already helps.
- When a request is closed or expires, accepted helpers read the details for 7 more days; 30 days after the end the request, its details and its offers are erased. The person asking can delete it earlier.
- Three distinct reporters hide a request, as for courses.
- The person asking can dismiss any offer and report it; the operator can remove an offer.

Decided in planning, from the code: an offer has its own id and no account id reaches a client; an offer stays valid when the helper drops the skill or pauses; renewal is once and adds 14 days to the current end; closing is final; three open requests and ten offers per helper per 24 hours; the request form lists every skill; a new consent version instead of rewording `2026-11-29`; the header link reads "Pomoc sąsiedzka" and is added in the last phase.

Follow-up outside this change: retiring consent versions `2026-10-21` and `2026-11-29` are contract migrations for later promotions.

Planned in the worktree `skill_net-s24` on the branch `docs/neighbour-help-requests-plan` (from `master` 0db8703). Start the implementation branch from `master` once the plan is merged.

Phase 1 (2026-11-29): the migration is `20261130120000_neighbour_help_requests.sql` and the consent version it publishes is `2026-11-30`. The plan asked for a version later than `2026-11-29` dated the day Phase 1 was written, and that day was 2026-11-29, so both take the next day. Phase 5 switches `CURRENT_CONSENT_VERSION` to `2026-11-30`.

Phase 2 (2026-11-29): the migration is `20261130130000_help_request_reports.sql`. Two choices the plan left open: a second report of the same offer answers `report_already_sent` (the first report dismisses the offer, so without an earlier check it would read `report_not_found`); and in `operator_list_content_reports` a reported offer the operator has not removed reads `visible`, meaning "not under moderation", though it is dismissed for the person asking. `operator_list_moderated_content` names its text columns `title`, `description` and `details`; an offer's note is in `description`.

Phase 5 (2026-11-29): `CURRENT_CONSENT_VERSION` is `2026-11-30`. Beyond the plan's list, the notice's location item, the reports item in `data.items` and `retention.reports` were also worded to cover requests and offers, so no sentence says "course" where it now means any reported content. The header link reads "Pomoc sąsiedzka" / "Neighbour help" / "Сусідська допомога". Smoke gained three checks: the header link after sign-in, its absence for an anonymous visitor, and the new notice paragraph.
