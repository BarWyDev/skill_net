import { z } from "zod";
import type { Database } from "@/db/database.types";
import type { Locale } from "@/lib/i18n/locale";
import { profile, type ProfileMessages } from "@/lib/i18n/messages/profile";
import type { SupabaseClient } from "@/lib/supabase";
import type { MyProfileDTO, NumberRevealDTO, SaveProfileInput, TaxonomyDTO } from "@/types";

// Never log input values here: postcodes, coordinates, skills, phones and availability are personal data.

type SaveMyProfileArgs = Database["public"]["Functions"]["save_my_profile"]["Args"];
type PauseMyAvailabilityArgs = Database["public"]["Functions"]["pause_my_availability"]["Args"];

// Codes raised by the triggers and RPCs in the profile migrations, and their message in the
// profile catalogue's `errors`.
const DB_ERRORS: Record<string, keyof ProfileMessages["errors"]> = {
  unknown_postcode: "unknownPostcode",
  postcode_required: "invalidPostcode",
  outside_poland: "outsidePoland",
  level_required: "levelRequired",
  level_not_applicable: "levelNotApplicable",
  invalid_phone: "invalidPhone",
};
const FOREIGN_KEY_VIOLATION = "23503";

export function saveErrorMessage(error: { code?: string; message?: string }, locale: Locale): string {
  const errors = profile[locale].errors;
  if (error.code === FOREIGN_KEY_VIOLATION) return errors.unknownSkill;
  const name = error.message !== undefined && Object.hasOwn(DB_ERRORS, error.message) ? DB_ERRORS[error.message] : null;
  return name ? errors[name] : errors.saveFailed;
}

export async function getTaxonomy(supabase: SupabaseClient): Promise<TaxonomyDTO> {
  const [categories, skills] = await Promise.all([
    supabase.from("skill_categories").select("slug, name_pl, used_in_crisis").order("sort"),
    supabase.from("skills").select("slug, category_slug, name_pl, has_level").order("category_slug").order("sort"),
  ]);
  if (categories.error) throw new Error(`getTaxonomy: ${categories.error.code}`);
  if (skills.error) throw new Error(`getTaxonomy: ${skills.error.code}`);

  return {
    categories: categories.data.map((c) => ({ slug: c.slug, name: c.name_pl, usedInCrisis: c.used_in_crisis })),
    skills: skills.data.map((s) => ({
      slug: s.slug,
      categorySlug: s.category_slug,
      name: s.name_pl,
      hasLevel: s.has_level,
    })),
  };
}

const myProfileSchema = z.object({
  location_source: z.enum(["postcode", "pin"]).nullable(),
  lat: z.number().nullable(),
  lng: z.number().nullable(),
  skills: z.array(
    z.object({
      slug: z.string(),
      level: z.union([z.literal(1), z.literal(2), z.literal(3)]).nullable(),
      crisis: z.boolean(),
    }),
  ),
  matchable: z.boolean(),
  complete: z.boolean(),
  paused: z.boolean(),
  paused_until: z.string().nullable(),
  phone: z.string().nullable(),
  phone_verified: z.boolean(),
  availability_slots: z.number().int().nullable(),
  show_on_map: z.boolean(),
  show_availability_in_crisis: z.boolean(),
  allow_contact_reveal: z.boolean(),
});

export async function getMyProfile(supabase: SupabaseClient): Promise<MyProfileDTO> {
  const { data, error } = await supabase.rpc("get_my_profile");
  if (error) throw new Error(`getMyProfile: ${error.code}`);

  const profile = myProfileSchema.parse(data);
  return {
    locationSource: profile.location_source,
    lat: profile.lat,
    lng: profile.lng,
    skills: profile.skills,
    matchable: profile.matchable,
    complete: profile.complete,
    paused: profile.paused,
    pausedUntil: profile.paused_until,
    phone: profile.phone,
    phoneVerified: profile.phone_verified,
    availabilitySlots: profile.availability_slots,
    showOnMap: profile.show_on_map,
    showAvailabilityInCrisis: profile.show_availability_in_crisis,
    allowContactReveal: profile.allow_contact_reveal,
  };
}

/** Every break-glass reveal of the caller's number, newest first (security audit F-11). */
export async function getMyNumberReveals(supabase: SupabaseClient): Promise<NumberRevealDTO[]> {
  const { data, error } = await supabase.rpc("get_my_number_reveals");
  if (error) throw new Error(`getMyNumberReveals: ${error.code}`);
  // The generated types mark the postcode non-null, but crises from before it was stored have none.
  return data.map((row) => ({
    revealedAt: row.revealed_at,
    crisisType: row.crisis_type,
    epicentrePostcode: (row.epicentre_postcode as string | null) ?? null,
  }));
}

/**
 * Saves the caller's location, whole skill set, phone, availability and visibility switches
 * atomically. A null switch is left unchanged. Returns a message in `locale` on failure.
 */
export async function saveMyProfile(
  supabase: SupabaseClient,
  input: SaveProfileInput,
  locale: Locale,
): Promise<{ ok: true } | { ok: false; message: string }> {
  // The generated types mark every RPC argument non-null, but SQL accepts nulls for these.
  const args = {
    p_location_source: input.locationSource,
    p_postcode: input.postcode,
    p_lat: input.lat,
    p_lng: input.lng,
    p_skills: input.skills.map((s) => ({ slug: s.slug, level: s.level, crisis: s.crisis })),
    p_phone: input.phone,
    p_availability_slots: input.availabilitySlots,
    p_show_on_map: input.showOnMap,
    p_show_availability_in_crisis: input.showAvailabilityInCrisis,
    p_allow_contact_reveal: input.allowContactReveal,
  } as SaveMyProfileArgs;
  const { error } = await supabase.rpc("save_my_profile", args);
  return error ? { ok: false, message: saveErrorMessage(error, locale) } : { ok: true };
}

// Codes raised by the pause RPCs and the `profiles_check_pause` trigger, and their message in the
// profile catalogue's `pause`.
const PAUSE_DB_ERRORS: Record<string, keyof ProfileMessages["pause"]> = {
  invalid_pause_until: "invalidDate",
  profile_required: "profileRequired",
};

/**
 * Pauses the caller's availability until `until` (`YYYY-MM-DD`, inclusive) or indefinitely when null.
 * Re-pausing replaces the previous pause. Returns a message in `locale` on failure.
 */
export async function pauseMyAvailability(
  supabase: SupabaseClient,
  until: string | null,
  locale: Locale,
): Promise<{ ok: true } | { ok: false; message: string }> {
  // The generated types mark the argument non-null, but SQL accepts null for an indefinite pause.
  const { error } = await supabase.rpc("pause_my_availability", { p_until: until } as PauseMyAvailabilityArgs);
  if (!error) return { ok: true };
  const messages = profile[locale].pause;
  const name = Object.hasOwn(PAUSE_DB_ERRORS, error.message) ? PAUSE_DB_ERRORS[error.message] : "failed";
  return { ok: false, message: messages[name] };
}

/** Ends the caller's pause. Idempotent. Returns a message in `locale` on failure. */
export async function resumeMyAvailability(
  supabase: SupabaseClient,
  locale: Locale,
): Promise<{ ok: true } | { ok: false; message: string }> {
  const { error } = await supabase.rpc("resume_my_availability");
  return error ? { ok: false, message: profile[locale].pause.resumeFailed } : { ok: true };
}

/**
 * Whether the signed-in resident should be sent to /profil: an incomplete or paused profile. Hiding
 * every skill from crises is a deliberate choice and is not nudged. Null when the check failed.
 */
export async function profileNeedsAttention(supabase: SupabaseClient): Promise<boolean | null> {
  try {
    const profile = await getMyProfile(supabase);
    return !profile.complete || profile.paused;
  } catch {
    return null;
  }
}

/** The coarsened centroid a profile would store for this postcode, or null if unknown. */
export async function lookupPostcode(
  supabase: SupabaseClient,
  postcode: string,
): Promise<{ lat: number; lng: number } | null> {
  const { data, error } = await supabase.rpc("lookup_postcode", { p_postcode: postcode });
  if (error) throw new Error(`lookupPostcode: ${error.code}`);
  return data[0] ?? null;
}
