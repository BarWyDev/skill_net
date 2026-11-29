# Neighbour Help Requests — Plan Brief

> Full plan: `context/changes/neighbour-help-requests/plan.md`
> Group plan: `context/foundation/neighbour-help-plan.md` (S-24 section)

## What & Why

Roadmap S-24 (FR-024). A resident asks for help tied to one skill; only neighbours nearby who declared that skill see the request; one of them offers, and the person asking hands the details (place, time, contact) only to the offers they accept. It gives residents an everyday reason to open the app and keep their skills current (PRD insight 2). The slice reverses a PRD non-goal, so its limits are the design: no board of offers, no browsing without the skill, no chat, no identity on either side.

## Starting Point

Neighbour courses (S-17) already have the rules this slice needs: who may take part, the 2 km squares, the "square shown on the public map" rule, text checks, and access through database functions only. Reports and operator decisions (S-23) exist for courses alone, wired to the courses table in six functions. There is no request, no offer and no `/pomoc`.

## Desired End State

A signed-in resident opens `/pomoc` from the header ("Pomoc sąsiedzka"). They add a request for any skill; it stays open 14 days and can be renewed once. A neighbour with that skill, in the nine squares around, sees it and clicks "Mogę pomóc", with an optional note. The person asking reads the note, the skill level and how old the account is, writes the details once, and accepts offer by offer. The accepted helper reads the details. Either can undo. A request or an offer that breaks the rules can be reported, and the operator hides or removes it.

## Key Decisions Made

| Decision                   | Choice                                                                  | Why (1 sentence)                                                                       | Source     |
| -------------------------- | ----------------------------------------------------------------------- | -------------------------------------------------------------------------------------- | ---------- |
| Who sees a request         | Only eligible neighbours who hold that skill                            | It is FR-024 as written and the reason to add skills to a profile.                     | Plan       |
| What is shown of an offer  | Level if the skill has one, account age as a band, an optional note     | Everyday skills have no level, so without a note all offers would look the same.       | Plan       |
| Pause                      | Does not hide requests or offers                                        | The people most likely to pause are the ones who need help.                            | Plan       |
| Contact in the details     | Allowed there, refused in the description and the note                  | There is no chat, so two people need a way to agree a time.                            | Plan       |
| Details                    | One text per request; each acceptance is its own click                  | Handing over stays deliberate per offer, with one text to keep current and to erase.   | Plan       |
| Undoing an acceptance      | The helper can resign; the person asking can take it back               | It is the only signal the two have without a chat.                                     | Plan       |
| After the first acceptance | The request stays open until closed or expired                          | It works for one helper and for several, and covers a helper who resigns.              | Plan       |
| After the end              | Details readable 7 more days; everything erased after 30                | A meeting just after the expiry still works, and a phone number does not stay forever. | Plan       |
| Reports on a request       | Three distinct reporters, as for courses                                | One rule on `/zasady`; two people in a quarrel cannot hide someone's request.          | Plan       |
| Reports on an offer        | The person asking can dismiss and report it; the operator can remove it | A person who may be vulnerable is not left alone with an abusive note.                 | Plan       |
| Handle for an offer        | Its own id; no account id ever reaches a client                         | The same helper cannot be recognised across requests.                                  | Plan       |
| Renewal                    | Once, adding 14 days to the current end                                 | A renewal clicked early is not wasted.                                                 | Plan       |
| Limits                     | Three open requests; ten offers per helper per 24 hours                 | The course limits, sized for requests.                                                 | Group plan |
| Area and sparse squares    | Nine squares; only squares the public map shows                         | One anonymity rule across the product.                                                 | Group plan |
| Consent                    | Sentence unchanged, notice changes, a new consent version               | Requests and offers are new personal data; the sentence already names neighbour help.  | Group plan |

## Scope

**In scope:**

- Two expand-only migrations: requests and offers; then the report kinds `help_request` and `help_offer`
- Two pgTAP suites; erasure and consent suites extended
- `/pomoc` with three sections, ten endpoints, a catalogue in three languages
- The report form reused for three kinds; `/zasady` text updated
- Privacy notice, consent version switch, operator instructions, header link

**Out of scope:**

- Email notifications (S-25), confirmation and history (S-26), remote help (S-27)
- A chat, replies to a note, a board of offers, any identity or distance
- Reopening a closed request, a second renewal, a cap on offers
- Action against a person; an operator page

## Architecture / Approach

Two tables with no client privileges, reached only through security-definer functions. One function says why a request is hidden and one says who sees it: the course rules plus "the viewer holds the skill", minus "paused". An offer's state is derived from four timestamps in one fixed order. Three clocks hang on the moment a request ended: gone from neighbours at once, details for 7 days, erased after 30, lazily, since the database has no scheduled jobs. The reports functions keep their signatures and gain a branch per kind. The page is plain forms in the shape of `/kursy`, with the existing map island.

## Phases at a Glance

| Phase                                    | What it delivers                                              | Key risk                                                           |
| ---------------------------------------- | ------------------------------------------------------------- | ------------------------------------------------------------------ |
| 1. Database: requests and offers         | Tables, rules, client functions, consent version row, tests   | A visibility or details hole; pinned by a named test per rule      |
| 2. Database: reports on requests, offers | Two new kinds in the reports functions, operator list, tests  | Breaking the course branch; the unchanged course suite guards it   |
| 3. The person asking                     | `/pomoc`, "Moje prośby", offers list with accept and dismiss  | Wording around handing over a phone number                         |
| 4. The helper and reporting              | Nearby list with map, "Moje oferty", report forms, rules text | Many offer states; each must be said in words in three languages   |
| 5. Notice, consent, navigation           | Notice, version switch, README, header link, staging walk     | Every resident passes `/zgoda` once; version on the database first |

**Prerequisites:** the local Supabase at `master`'s migrations (or a scratch copy); `.staging-db-url`, `.env` and `.dev.vars` in the worktree; three eligible test residents in one visible square on staging, one without the skill.
**Estimated effort:** five sessions, one per phase; one promotion with a new consent version.

## Open Risks & Assumptions

- Two strangers meet with no identity shown. The answers are the eligibility rules, the deliberate hand-over, the safety advice by the accept button, and reports. Revisit after the first real requests.
- A quiet start: until S-25 a request is seen only by neighbours who open the app, and in a small pilot most squares are below five people, so many requests will be hidden.
- A pause removes the resident from the map's count, so in a square with exactly five people it can hide the square and the request with it.
- With a small audience the three-report hide will rarely fire; a bad request waits for the operator (Open Roadmap Question 16).
- The details may hold a phone number as free text. It is read by every accepted helper and stays up to 30 days after the request ends.
- Taking an acceptance back does not unsee the details; the page says so.
- Deleting requests resets what the limits can count; S-25 needs its own limit per recipient.
- The Ukrainian text waits for a native reader (Open Roadmap Question 13).

## Success Criteria (Summary)

- On staging a request is visible only to the neighbour with the skill, and the details reach only the accepted helper.
- A reported request is hidden and restored by the operator from the README alone; a reported offer disappears for the person asking.
- Unregistering either person removes their side at once, and nothing of a request remains 30 days after it ended.
