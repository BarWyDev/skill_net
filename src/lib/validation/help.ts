import { z } from "zod";
import { checkCourseText, COURSE_TEXT_BOUNDS, type CourseTextField } from "@/lib/course-text";
import { format } from "@/lib/i18n/format";
import type { Locale } from "@/lib/i18n/locale";
import { help, type HelpMessages } from "@/lib/i18n/messages/help";
import type { HelpRequestInput } from "@/types";

type ErrorCode = keyof HelpMessages["errors"];
// The schemas' messages are codes: keys of the help catalogue's `errors`, like the codes the
// database raises. `helpMessage` turns a code into text for the request's language.
const code = (name: ErrorCode): ErrorCode => name;

// The numbers a message names.
const MESSAGE_VALUES: Partial<Record<ErrorCode, Record<string, number>>> = {
  help_description_invalid: COURSE_TEXT_BOUNDS.help_description,
  help_details_invalid: COURSE_TEXT_BOUNDS.help_details,
  offer_note_invalid: COURSE_TEXT_BOUNDS.offer_note,
};

/** The message for a code in `locale`, or `fallback`'s when the catalogue has no such code. */
export function helpMessage(locale: Locale, name: string | undefined, fallback: ErrorCode): string {
  const errors = help[locale].errors;
  const known = name !== undefined && Object.hasOwn(errors, name) ? (name as ErrorCode) : fallback;
  return format(errors[known], MESSAGE_VALUES[known] ?? {});
}

const helpText = (field: CourseTextField) =>
  z.string().transform((value, ctx) => {
    const result = checkCourseText(value, field);
    if (!result.ok) {
      ctx.addIssue({ code: "custom", message: result.code });
      return z.NEVER;
    }
    return result.text;
  });

const requestFields = {
  description: helpText("help_description"),
  details: helpText("help_details"),
};

const idSchema = z.uuid(code("help_not_found"));
const offerIdSchema = z.uuid(code("help_offer_not_found"));

const createSchema = z.object({
  // Whether the skill exists is checked by create_help_request, the single source of truth.
  skill_slug: z.string().regex(/^[a-z-]{1,40}$/, code("help_skill_unknown")),
  ...requestFields,
});
const updateSchema = z.object({ id: idSchema, ...requestFields });
const deleteSchema = z.object({
  id: idSchema,
  confirm: z.literal("1", code("delete_confirm")),
});

type Parsed<T> = { success: true; data: T } | { success: false; message: string };

const text = (form: FormData, name: string) => {
  const value = form.get(name);
  return typeof value === "string" ? value : "";
};

const firstMessage = (error: z.ZodError, locale: Locale) =>
  helpMessage(locale, error.issues.at(0)?.message, "invalid_form");

// The description's bounds start above 0, so the normalised text is never null.
const requestInput = (data: { description: string | null; details: string | null }): HelpRequestInput => ({
  description: data.description ?? "",
  details: data.details,
});

/** Parses the new request form. Messages are in `locale` and safe to show. */
export function parseCreateHelpForm(form: FormData, locale: Locale): Parsed<HelpRequestInput & { skillSlug: string }> {
  const result = createSchema.safeParse({
    skill_slug: text(form, "skill_slug"),
    description: text(form, "description"),
    details: text(form, "details"),
  });
  if (!result.success) return { success: false, message: firstMessage(result.error, locale) };
  return { success: true, data: { skillSlug: result.data.skill_slug, ...requestInput(result.data) } };
}

/** Parses the edit form of an existing request. */
export function parseUpdateHelpForm(form: FormData, locale: Locale): Parsed<HelpRequestInput & { id: string }> {
  const result = updateSchema.safeParse({
    id: text(form, "id"),
    description: text(form, "description"),
    details: text(form, "details"),
  });
  if (!result.success) return { success: false, message: firstMessage(result.error, locale) };
  return { success: true, data: { id: result.data.id, ...requestInput(result.data) } };
}

/** Parses a form that carries only the request id: renew, close, withdraw an offer. */
export function parseHelpIdForm(form: FormData, locale: Locale): Parsed<string> {
  const result = idSchema.safeParse(text(form, "id"));
  return result.success
    ? { success: true, data: result.data }
    : { success: false, message: helpMessage(locale, "help_not_found", "help_not_found") };
}

/** Parses the delete form, which needs the "Usuwam prośbę i wszystkie oferty" tick. */
export function parseDeleteHelpForm(form: FormData, locale: Locale): Parsed<string> {
  const result = deleteSchema.safeParse({ id: text(form, "id"), confirm: form.get("confirm") ?? undefined });
  return result.success
    ? { success: true, data: result.data.id }
    : { success: false, message: firstMessage(result.error, locale) };
}

const offerHelpSchema = z.object({ id: idSchema, note: helpText("offer_note") });

/** Parses "Mogę pomóc": the request id and the optional note. */
export function parseOfferHelpForm(form: FormData, locale: Locale): Parsed<{ requestId: string; note: string | null }> {
  const result = offerHelpSchema.safeParse({ id: text(form, "id"), note: text(form, "note") });
  if (!result.success) return { success: false, message: firstMessage(result.error, locale) };
  return { success: true, data: { requestId: result.data.id, note: result.data.note } };
}

/** Parses a form that carries only an offer id: accept, dismiss, take back. */
export function parseOfferIdForm(form: FormData, locale: Locale): Parsed<string> {
  const result = offerIdSchema.safeParse(text(form, "offer_id"));
  return result.success
    ? { success: true, data: result.data }
    : { success: false, message: helpMessage(locale, "help_offer_not_found", "help_offer_not_found") };
}
