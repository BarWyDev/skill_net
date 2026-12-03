import { z } from "zod";
import type { Database } from "@/db/database.types";
import { format, formatDate } from "@/lib/i18n/format";
import type { Locale } from "@/lib/i18n/locale";
import { help } from "@/lib/i18n/messages/help";
import { REPORT_REASONS } from "@/lib/report-reasons";
import type { Result } from "@/lib/services/courses";
import type { SupabaseClient } from "@/lib/supabase";
import { helpMessage } from "@/lib/validation/help";
import type {
  HelpHiddenReason,
  HelpOfferForRequesterDTO,
  HelpRequestInput,
  MyHelpOfferDTO,
  MyHelpRequestDTO,
  NearbyHelpRequestDTO,
} from "@/types";

// Never log input values here: descriptions, details and notes can name a place, a person or a phone.

type CreateHelpArgs = Database["public"]["Functions"]["create_help_request"]["Args"];
type UpdateHelpArgs = Database["public"]["Functions"]["update_help_request"]["Args"];

/** The message in `locale` for a code raised by the RPCs in the neighbour help requests migration. */
export function helpErrorMessage(error: { message?: string }, locale: Locale): string {
  return helpMessage(locale, error.message, "generic");
}

/**
 * Why a request is hidden, in `locale`. `eligibleOn` is the requester's own date from getCourseArea,
 * which for a recent move is the day the request comes back.
 */
export function helpHiddenReasonLabel(reason: HelpHiddenReason, eligibleOn: string | null, locale: Locale): string {
  const labels = help[locale].hidden;
  if (reason === "recent_move" && eligibleOn) {
    return format(labels.recent_move_until, { date: formatDate(locale, eligibleOn) });
  }
  return labels[reason];
}

const hiddenReasonSchema = z.enum([
  "operator_hidden",
  "reports_pending",
  "closed",
  "expired",
  "no_location",
  "recent_move",
  "square_hidden",
]);

const myHelpRequestSchema = z.object({
  id: z.string(),
  skill_slug: z.string(),
  category_slug: z.string(),
  description: z.string(),
  details: z.string().nullable(),
  expires_on: z.string(),
  renewed: z.boolean(),
  is_closed: z.boolean(),
  is_expired: z.boolean(),
  erase_on: z.string().nullable(),
  hidden_reason: hiddenReasonSchema.nullable(),
  moderation_reasons: z.array(z.enum(REPORT_REASONS)).nullable(),
  awaiting_review: z.boolean(),
  waiting_count: z.number().int(),
  accepted_count: z.number().int(),
});

/** The caller's requests, newest first, until 30 days after each one ended. */
export async function getMyHelpRequests(supabase: SupabaseClient): Promise<MyHelpRequestDTO[]> {
  const { data, error } = await supabase.rpc("get_my_help_requests");
  if (error) throw new Error(`getMyHelpRequests: ${error.code}`);
  return z
    .array(myHelpRequestSchema)
    .parse(data)
    .map((r) => ({
      id: r.id,
      skillSlug: r.skill_slug,
      categorySlug: r.category_slug,
      description: r.description,
      details: r.details,
      expiresOn: r.expires_on,
      renewed: r.renewed,
      isClosed: r.is_closed,
      isExpired: r.is_expired,
      eraseOn: r.erase_on,
      hiddenReason: r.hidden_reason,
      moderationReasons: r.moderation_reasons,
      awaitingReview: r.awaiting_review,
      waitingCount: r.waiting_count,
      acceptedCount: r.accepted_count,
    }));
}

const offerForRequesterSchema = z.object({
  offer_id: z.string(),
  request_id: z.string(),
  state: z.enum(["waiting", "accepted", "resigned"]),
  skill_level: z.union([z.literal(1), z.literal(2), z.literal(3)]).nullable(),
  account_age: z.enum(["under_3_months", "under_1_year", "over_1_year"]),
  note: z.string().nullable(),
  reported: z.boolean(),
});

/** The offers on the caller's requests that they can still act on, by request, accepted first. */
export async function getMyHelpRequestOffers(supabase: SupabaseClient): Promise<HelpOfferForRequesterDTO[]> {
  const { data, error } = await supabase.rpc("get_my_help_request_offers");
  if (error) throw new Error(`getMyHelpRequestOffers: ${error.code}`);
  return z
    .array(offerForRequesterSchema)
    .parse(data)
    .map((o) => ({
      id: o.offer_id,
      requestId: o.request_id,
      state: o.state,
      skillLevel: o.skill_level,
      accountAge: o.account_age,
      note: o.note,
      reported: o.reported,
    }));
}

// The generated types mark every RPC argument non-null, but SQL accepts null details.
const requestArgs = (input: HelpRequestInput) => ({
  p_description: input.description,
  p_details: input.details,
});

export async function createHelpRequest(
  supabase: SupabaseClient,
  input: HelpRequestInput & { skillSlug: string },
  locale: Locale,
): Promise<Result<{ id: string }>> {
  const args = { p_skill_slug: input.skillSlug, ...requestArgs(input) } as CreateHelpArgs;
  const { data, error } = await supabase.rpc("create_help_request", args);
  return error ? { ok: false, message: helpErrorMessage(error, locale) } : { ok: true, id: data };
}

export async function updateHelpRequest(
  supabase: SupabaseClient,
  input: HelpRequestInput & { id: string },
  locale: Locale,
): Promise<Result> {
  const args = { p_id: input.id, ...requestArgs(input) } as UpdateHelpArgs;
  const { error } = await supabase.rpc("update_help_request", args);
  return error ? { ok: false, message: helpErrorMessage(error, locale) } : { ok: true };
}

/** The one renewal: 14 more days. */
export async function renewHelpRequest(supabase: SupabaseClient, id: string, locale: Locale): Promise<Result> {
  const { error } = await supabase.rpc("renew_help_request", { p_id: id });
  return error ? { ok: false, message: helpErrorMessage(error, locale) } : { ok: true };
}

/** Closes a request for good. */
export async function closeHelpRequest(supabase: SupabaseClient, id: string, locale: Locale): Promise<Result> {
  const { error } = await supabase.rpc("close_help_request", { p_id: id });
  return error ? { ok: false, message: helpErrorMessage(error, locale) } : { ok: true };
}

/** Deletes a request and every offer on it. */
export async function deleteHelpRequest(supabase: SupabaseClient, id: string, locale: Locale): Promise<Result> {
  const { error } = await supabase.rpc("delete_help_request", { p_id: id });
  return error ? { ok: false, message: helpErrorMessage(error, locale) } : { ok: true };
}

/** Accepts a waiting offer: the helper reads the details from now on. */
export async function acceptHelpOffer(supabase: SupabaseClient, offerId: string, locale: Locale): Promise<Result> {
  const { error } = await supabase.rpc("accept_help_offer", { p_offer_id: offerId });
  return error ? { ok: false, message: helpErrorMessage(error, locale) } : { ok: true };
}

/** "No, thank you" for a waiting or resigned offer, and taking back an acceptance. */
export async function dismissHelpOffer(supabase: SupabaseClient, offerId: string, locale: Locale): Promise<Result> {
  const { error } = await supabase.rpc("dismiss_help_offer", { p_offer_id: offerId });
  return error ? { ok: false, message: helpErrorMessage(error, locale) } : { ok: true };
}

const offerStateSchema = z.enum(["waiting", "accepted", "resigned", "withdrawn", "dismissed", "removed"]);
const polygonSchema = z.object({
  type: z.literal("Polygon"),
  coordinates: z.array(z.array(z.array(z.number()))),
});

const nearbyHelpRequestSchema = z.object({
  id: z.string(),
  skill_slug: z.string(),
  category_slug: z.string(),
  description: z.string(),
  cell: polygonSchema,
  expires_on: z.string(),
  offer_state: offerStateSchema.nullable(),
  reported: z.boolean(),
});

/** Open requests around the caller for skills the caller holds, ordered by square, then end, then id. */
export async function getNearbyHelpRequests(supabase: SupabaseClient): Promise<NearbyHelpRequestDTO[]> {
  const { data, error } = await supabase.rpc("get_nearby_help_requests");
  if (error) throw new Error(`getNearbyHelpRequests: ${error.code}`);
  return z
    .array(nearbyHelpRequestSchema)
    .parse(data)
    .map((r) => ({
      id: r.id,
      skillSlug: r.skill_slug,
      categorySlug: r.category_slug,
      description: r.description,
      cell: r.cell,
      expiresOn: r.expires_on,
      offerState: r.offer_state,
      reported: r.reported,
    }));
}

const myHelpOfferSchema = z.object({
  request_id: z.string(),
  skill_slug: z.string(),
  category_slug: z.string(),
  description: z.string(),
  note: z.string().nullable(),
  state: z.enum(["waiting", "accepted", "resigned", "dismissed", "removed"]),
  request_ended: z.boolean(),
  details: z.string().nullable(),
  details_until: z.string().nullable(),
  moderation: z.enum(["operator_hidden", "reports_pending"]).nullable(),
  removed_reason: z.enum(REPORT_REASONS).nullable(),
  reported: z.boolean(),
});

/** The caller's offers, newest first, until 30 days after each request ended. */
export async function getMyHelpOffers(supabase: SupabaseClient): Promise<MyHelpOfferDTO[]> {
  const { data, error } = await supabase.rpc("get_my_help_offers");
  if (error) throw new Error(`getMyHelpOffers: ${error.code}`);
  return z
    .array(myHelpOfferSchema)
    .parse(data)
    .map((o) => ({
      requestId: o.request_id,
      skillSlug: o.skill_slug,
      categorySlug: o.category_slug,
      description: o.description,
      note: o.note,
      state: o.state,
      requestEnded: o.request_ended,
      details: o.details,
      detailsUntil: o.details_until,
      moderation: o.moderation,
      removedReason: o.removed_reason,
      reported: o.reported,
    }));
}

type OfferHelpArgs = Database["public"]["Functions"]["offer_help"]["Args"];

/** "Mogę pomóc", with an optional note. */
export async function offerHelp(
  supabase: SupabaseClient,
  input: { requestId: string; note: string | null },
  locale: Locale,
): Promise<Result> {
  // The generated types mark every RPC argument non-null, but SQL accepts a null note.
  const args = { p_request_id: input.requestId, p_note: input.note } as OfferHelpArgs;
  const { error } = await supabase.rpc("offer_help", args);
  return error ? { ok: false, message: helpErrorMessage(error, locale) } : { ok: true };
}

/** Withdraws a waiting offer or resigns from an accepted one. */
export async function withdrawHelpOffer(supabase: SupabaseClient, requestId: string, locale: Locale): Promise<Result> {
  const { error } = await supabase.rpc("withdraw_help_offer", { p_request_id: requestId });
  return error ? { ok: false, message: helpErrorMessage(error, locale) } : { ok: true };
}
