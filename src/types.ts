// Shared entity and DTO types for the page, the API and the React islands.

import type { Polygon } from "geojson";
import type { ReportReason } from "@/lib/report-reasons";

export type SkillLevel = 1 | 2 | 3;
export type LocationSource = "postcode" | "pin";

export interface SkillCategoryDTO {
  slug: string;
  name: string;
  /** False for a category whose skills take no part in crises (everyday help). */
  usedInCrisis: boolean;
}

export interface SkillDTO {
  slug: string;
  categorySlug: string;
  name: string;
  hasLevel: boolean;
}

export interface ProfileSkillDTO {
  slug: string;
  level: SkillLevel | null;
  /** V2: the skill takes part in crisis matching. Off, it still counts on the map. */
  crisis: boolean;
}

/** One break-glass reveal of the caller's number: never the coordinator or their reason. */
export interface NumberRevealDTO {
  revealedAt: string;
  crisisType: string;
  epicentrePostcode: string | null;
}

/** The caller's profile. The postcode is never stored, so it is never returned. */
export interface MyProfileDTO {
  locationSource: LocationSource | null;
  lat: number | null;
  lng: number | null;
  skills: ProfileSkillDTO[];
  /** Complete, not paused and with a skill used in crises: the resident can appear in a crisis ranking. */
  matchable: boolean;
  /** A location and at least one skill, whether paused or not. */
  complete: boolean;
  /** A pause is in effect now. */
  paused: boolean;
  /** Last paused day (`YYYY-MM-DD`, inclusive, Warsaw calendar); null when indefinite or not paused. */
  pausedUntil: string | null;
  /** Normalised `+48XXXXXXXXX`. Only ever returned to its owner. */
  phone: string | null;
  phoneVerified: boolean;
  /** 28-bit mask, see `src/lib/availability.ts`; null = not declared. */
  availabilitySlots: number | null;
  /** V1: counted on the public density map (from the next daily refresh). */
  showOnMap: boolean;
  /** V3: the coordinator sees declared availability in a crisis. */
  showAvailabilityInCrisis: boolean;
  /** V4: the coordinator may reveal the number in an emergency (break-glass). */
  allowContactReveal: boolean;
}

export interface TaxonomyDTO {
  categories: SkillCategoryDTO[];
  skills: SkillDTO[];
}

/** Parsed profile form, ready for the `save_my_profile` RPC. */
export interface SaveProfileInput {
  locationSource: LocationSource | null;
  /** With `locationSource: "postcode"`, null means "keep the stored location". */
  postcode: string | null;
  lat: number | null;
  lng: number | null;
  skills: ProfileSkillDTO[];
  /** Normalised `+48XXXXXXXXX`; null deletes the stored number. */
  phone: string | null;
  /** Non-zero 28-bit mask; null = not declared. */
  availabilitySlots: number | null;
  /** The switches V1, V3 and V4; null leaves the stored value unchanged. */
  showOnMap: boolean | null;
  showAvailabilityInCrisis: boolean | null;
  allowContactReveal: boolean | null;
}

export interface CrisisTypeDTO {
  slug: string;
  name: string;
}

export type RadiusKm = 1 | 2 | 5 | 10 | 20;

/** Parsed crisis activation form, ready for the `activate_crisis` RPC. */
export interface ActivateCrisisInput {
  crisisType: string;
  locationSource: LocationSource;
  /** Set for `locationSource: "postcode"`; the server resolves the raw centroid from it. */
  postcode: string | null;
  lat: number | null;
  lng: number | null;
  radiusKm: RadiusKm;
  /** Why the crisis is activated, trimmed. Stored with the crisis (security audit F-02). */
  reason: string;
  /** An exercise: nobody is alerted and break-glass is refused. */
  exercise: boolean;
}

/** A ready exercise from `crisis_scenarios`, started with one click. */
export interface CrisisScenarioDTO {
  slug: string;
  name: string;
  typeName: string;
  postcode: string;
  radiusKm: number;
}

export interface CrisisDTO {
  id: string;
  typeName: string;
  radiusKm: number;
  /** The typed postcode, or the one nearest to a pinned epicentre: a place label, not an address. */
  epicentrePostcode: string | null;
  activatedAt: string;
  endedAt: string | null;
  /**
   * For an active crisis, the residents the coordinator can currently see in its list (paused and
   * erased residents excluded). For an ended crisis, the frozen count from activation.
   */
  matchCount: number;
  /**
   * For an active crisis, how many of those residents have a phone but declined an emergency
   * reveal (never who). 0 for an ended crisis.
   */
  revealDeclinedCount: number;
  status: "active" | "ended";
  /** An exercise: nobody is alerted and break-glass is refused. Set at activation, never changed. */
  isExercise: boolean;
}

export type CrisisSkillTier = "priority" | "supporting";

/** One skill of the crisis type's matrix: how many people on the visible list have it. */
export interface CrisisCoverageDTO {
  slug: string;
  name: string;
  tier: CrisisSkillTier;
  people: number;
  /** Of `people`, those who share their availability and declare it for the current hour. */
  availableNow: number;
}

/** One ranked row. No identity, no coordinates and no score: only what the coordinator needs. */
export interface CrisisMatchDTO {
  rank: number;
  /** The stable per-crisis order behind the "Osoba #N" pseudonym. */
  position: number;
  /** Rounded to 0.5 km in the database. */
  distanceKm: number;
  skills: { slug: string; name: string; tier: CrisisSkillTier; level: SkillLevel | null }[];
  /** Whether the resident left a phone number. The number itself never reaches the coordinator. */
  hasPhone: boolean;
  /** The resident's current declaration (see src/lib/availability.ts); null = not declared. */
  availabilitySlots: number | null;
  /** The declaration checked against the Warsaw clock when the page is viewed; null = not declared. */
  availableNow: boolean | null;
}

/**
 * One row of a break-glass reveal. It exists only in the response to a reveal that wrote an audit
 * row; it is never stored, cached or put in a URL.
 */
export interface CrisisContactDTO extends Omit<CrisisMatchDTO, "hasPhone"> {
  /** The resident's current number, normalised `+48XXXXXXXXX`. */
  phone: string;
  phoneVerified: boolean;
}

/** A predefined crisis team template (S-10). Templates change only by migration. */
export interface TeamTemplateDTO {
  slug: string;
  name: string;
  /** In template order; `slots` is how many people the role needs per team. */
  roles: { slug: string; name: string; slots: number }[];
}

/** One team member. No identity, like CrisisMatchDTO; `skills` are the ones that qualify them for the role. */
export interface TeamMemberDTO {
  rank: number;
  /** The stable per-crisis order behind the "Osoba #N" pseudonym. */
  position: number;
  /** Rounded to 0.5 km in the database. */
  distanceKm: number;
  /** The member's current skills that qualify them for their role, best level first. */
  skills: { slug: string; name: string; level: SkillLevel | null }[];
  hasPhone: boolean;
  availabilitySlots: number | null;
  availableNow: boolean | null;
}

/** An assembled team. It is computed per request and never stored. */
export interface CrisisTeamDTO {
  /** 1-based, in output order: complete teams first, then the partial one. */
  number: number;
  complete: boolean;
  /** One entry per slot, in template role order; `member` is null for an unfilled slot. */
  slots: { roleSlug: string; roleName: string; member: TeamMemberDTO | null }[];
}

/** 1: 5–9, 2: 10–24, 3: 25 or more distinct residents. Cells with fewer than 5 are never returned. */
export type DensityBand = 1 | 2 | 3;

/** One public 2 km cell of the skills-density map (S-11). No count, no id, no sub-cell coordinate. */
export interface DensityCellDTO {
  cell: Polygon;
  band: DensityBand;
}

/** Where a reported course stands: hidden by the operator, or hidden until the operator decides (S-23). */
export type CourseModeration = "operator_hidden" | "reports_pending";

/**
 * Why a course is hidden from every neighbour, in the order the database checks (S-17). The two
 * moderation states come first (S-23).
 */
export type CourseHiddenReason =
  | CourseModeration
  | "closed"
  | "expired"
  | "paused"
  | "skill_removed"
  | "no_location"
  | "recent_move"
  | "square_hidden";

/** Whether a resident may view, create and sign up for courses, or the first missing condition. */
export type CourseEligibility = "ok" | "no_location" | "recent_move" | "too_new" | "unconfirmed" | "no_consent";

/** The caller's course standing: the eligibility and their 3×3 block of 2 km squares. */
export interface CourseAreaDTO {
  eligibility: CourseEligibility;
  /** The day (`YYYY-MM-DD`, Warsaw) a resident who only waits (too_new, recent_move) becomes eligible. */
  eligibleOn: string | null;
  /** Null unless eligible. */
  block: Polygon | null;
}

/** Parsed course form, ready for `create_course` or `update_course`. Texts are normalised. */
export interface CourseInput {
  title: string;
  description: string;
  durationMinutes: number;
  /** Null: no limit. */
  capacity: number | null;
  /** Only active sign-ups read it. Null: not given yet. */
  meetingDetails: string | null;
}

/** One of the organiser's own courses. Sign-ups are a count, never who. */
export interface MyCourseDTO extends CourseInput {
  id: string;
  skillSlug: string;
  isOpen: boolean;
  /** The last visible day (`YYYY-MM-DD`, Warsaw): 90 days after opening or renewal. */
  expiresOn: string;
  /** Active (not withdrawn) sign-ups. */
  signupCount: number;
  /** Null: visible to eligible neighbours around its square. */
  hiddenReason: CourseHiddenReason | null;
  /** The 90 days have passed, whatever `hiddenReason` says first. */
  isExpired: boolean;
  /**
   * While `reports_pending`: the distinct reasons neighbours gave. While `operator_hidden`: the
   * operator's reason. Otherwise null. Never a note, a reporter or a count.
   */
  moderationReasons: ReportReason[] | null;
  /** Hidden by the operator, and the organiser changed the text since. */
  awaitingReview: boolean;
}

/** An open course around the viewer (S-17). Never the organiser, level, creation date or meeting details. */
export interface NearbyCourseDTO {
  id: string;
  skillName: string;
  categoryName: string;
  title: string;
  description: string;
  durationMinutes: number;
  /** Null: no limit. */
  placesLeft: number | null;
  isFull: boolean;
  /** The viewer has an active sign-up. */
  signedUp: boolean;
  /** The viewer reported the course's current text. */
  reported: boolean;
  /** The course's 2 km square. */
  cell: Polygon;
}

/** One of the viewer's active sign-ups, with the organiser's meeting details. */
export interface MyCourseSignupDTO {
  id: string;
  skillName: string;
  categoryName: string;
  title: string;
  description: string;
  durationMinutes: number;
  /** Null: the organiser has not given them yet, or the operator hid the course. */
  meetingDetails: string | null;
  /** False while the course is hidden from neighbours (closed, expired, paused, …). */
  available: boolean;
  /** The viewer reported the course's current text. */
  reported: boolean;
  /** Null: the course is not under moderation. */
  moderation: CourseModeration | null;
}

/**
 * Why a help request is hidden from every neighbour, in the order the database checks (S-24). No
 * `paused`: a pause hides nothing here. No `skill_removed`: the person asking need not hold the skill.
 */
export type HelpHiddenReason =
  CourseModeration | "closed" | "expired" | "no_location" | "recent_move" | "square_hidden";

/** The state of an offer of help, derived in one order by `help_offer_state` (S-24). */
export type HelpOfferState = "waiting" | "accepted" | "resigned" | "withdrawn" | "dismissed" | "removed";

/** The helper's account age as the person asking sees it: a band, never a date. */
export type AccountAgeBand = "under_3_months" | "under_1_year" | "over_1_year";

/** Parsed request form, ready for `create_help_request` or `update_help_request`. Texts are normalised. */
export interface HelpRequestInput {
  description: string;
  /** Place, time and contact, read only by accepted helpers. Null: not given yet. */
  details: string | null;
}

/** One of the caller's own help requests. Offers are counts here; their rows are separate. */
export interface MyHelpRequestDTO extends HelpRequestInput {
  id: string;
  skillSlug: string;
  categorySlug: string;
  /** The last open day (`YYYY-MM-DD`, Warsaw). */
  expiresOn: string;
  /** The one renewal has been used. */
  renewed: boolean;
  isClosed: boolean;
  isExpired: boolean;
  /** The day the request and its offers are erased, once it has ended. */
  eraseOn: string | null;
  /** Null: visible to eligible neighbours with the skill around its square. */
  hiddenReason: HelpHiddenReason | null;
  /** As in `MyCourseDTO`: never a note, a reporter or a count. */
  moderationReasons: ReportReason[] | null;
  awaitingReview: boolean;
  waitingCount: number;
  acceptedCount: number;
}

/**
 * An offer on one of the caller's requests, as the person asking sees it: never an account id, a
 * name, a square or a date. Only the states the person asking can still act on are listed.
 */
export interface HelpOfferForRequesterDTO {
  id: string;
  requestId: string;
  state: Extract<HelpOfferState, "waiting" | "accepted" | "resigned">;
  /** The helper's current level of the request's skill; null when it has none or they dropped it. */
  skillLevel: 1 | 2 | 3 | null;
  accountAge: AccountAgeBand;
  note: string | null;
  /** The caller reported this offer. */
  reported: boolean;
}

/**
 * An open request around the viewer for a skill the viewer holds (S-24). Never the person asking,
 * the details, a count of offers or a creation date.
 */
export interface NearbyHelpRequestDTO {
  id: string;
  skillSlug: string;
  categorySlug: string;
  description: string;
  /** The request's 2 km square. */
  cell: Polygon;
  /** The last open day (`YYYY-MM-DD`, Warsaw). */
  expiresOn: string;
  /** The state of the viewer's own offer on it, or null. */
  offerState: HelpOfferState | null;
  /** The viewer reported the request's current text. */
  reported: boolean;
}

/** One of the viewer's offers of help, as the helper sees it. A withdrawn offer is not listed. */
export interface MyHelpOfferDTO {
  requestId: string;
  skillSlug: string;
  categorySlug: string;
  description: string;
  /** The helper's own note. */
  note: string | null;
  state: Exclude<HelpOfferState, "withdrawn">;
  requestEnded: boolean;
  /** The hand-over text: only while accepted, not hidden by the operator and up to 7 days after the end. */
  details: string | null;
  /** The last day the details are shown, while they are. */
  detailsUntil: string | null;
  /** The request's moderation state, or null. */
  moderation: CourseModeration | null;
  /** The operator's reason for a removed offer. */
  removedReason: ReportReason | null;
  /** The viewer reported the request's current text. */
  reported: boolean;
}
