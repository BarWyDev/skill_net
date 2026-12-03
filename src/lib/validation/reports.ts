import { z } from "zod";
import { checkCourseText, COURSE_TEXT_BOUNDS } from "@/lib/course-text";
import { format } from "@/lib/i18n/format";
import type { Locale } from "@/lib/i18n/locale";
import { reports, type ReportMessages } from "@/lib/i18n/messages/reports";
import { REPORT_REASONS, type ReportReason } from "@/lib/report-reasons";

type ErrorCode = keyof ReportMessages["errors"];
// The schema's messages are codes: keys of the reports catalogue's `errors`, like the codes
// `report_content` raises. `reportMessage` turns a code into text for the request's language.
const code = (name: ErrorCode): ErrorCode => name;

// The numbers a message names.
const MESSAGE_VALUES: Partial<Record<ErrorCode, Record<string, number>>> = {
  report_note_invalid: COURSE_TEXT_BOUNDS.report_note,
};

/** The kinds of content a resident can report: the `p_kind` of report_content. */
export const REPORT_KINDS = ["course", "help_request", "help_offer"] as const;
export type ReportKind = (typeof REPORT_KINDS)[number];

/**
 * The message for a code in `locale`, or `fallback`'s when the catalogue has no such code. A
 * message that names the item (not found, own, already sent) is picked for `kind`.
 */
export function reportMessage(
  locale: Locale,
  name: string | undefined,
  fallback: ErrorCode,
  kind: ReportKind = "course",
): string {
  const errors = reports[locale].errors;
  const known = name !== undefined && Object.hasOwn(errors, name) ? (name as ErrorCode) : fallback;
  const entry = errors[known];
  return format(typeof entry === "string" ? entry : entry[kind], MESSAGE_VALUES[known] ?? {});
}

const reportSchema = z
  .object({
    id: z.uuid(code("report_not_found")),
    reason: z.enum(REPORT_REASONS, code("report_reason_invalid")),
    note: z.string().transform((value, ctx) => {
      const result = checkCourseText(value, "report_note");
      if (!result.ok) {
        ctx.addIssue({ code: "custom", message: result.code });
        return z.NEVER;
      }
      return result.text;
    }),
  })
  // report_content refuses it too; here the resident learns it without a round trip to the database.
  .refine((data) => data.reason !== "other" || data.note !== null, code("report_note_required"));

type Parsed<T> = { success: true; data: T } | { success: false; message: string };

const text = (form: FormData, name: string) => {
  const value = form.get(name);
  return typeof value === "string" ? value : "";
};

export interface ReportInput {
  itemId: string;
  reason: ReportReason;
  /** Normalised. Null: not given. */
  note: string | null;
}

/**
 * Parses the report form of one item of `kind`. The kind comes from the endpoint, not the form.
 * Messages are in `locale` and safe to show.
 */
export function parseReportForm(form: FormData, locale: Locale, kind: ReportKind = "course"): Parsed<ReportInput> {
  const result = reportSchema.safeParse({
    id: text(form, "id"),
    reason: text(form, "reason"),
    note: text(form, "note"),
  });
  if (!result.success) {
    return {
      success: false,
      message: reportMessage(locale, result.error.issues.at(0)?.message, "invalid_form", kind),
    };
  }
  return { success: true, data: { itemId: result.data.id, reason: result.data.reason, note: result.data.note } };
}

const helpKindSchema = z.enum(["help_request", "help_offer"]);

/**
 * Parses the report form of a help request or an offer: the kind is a hidden field, and only these
 * two are accepted, so /api/pomoc/zglos never reports a course.
 */
export function parseHelpReportForm(
  form: FormData,
  locale: Locale,
): Parsed<ReportInput & { kind: z.infer<typeof helpKindSchema> }> {
  const kind = helpKindSchema.safeParse(text(form, "kind"));
  if (!kind.success) return { success: false, message: reportMessage(locale, "report_kind_invalid", "invalid_form") };
  const parsed = parseReportForm(form, locale, kind.data);
  return parsed.success ? { success: true, data: { kind: kind.data, ...parsed.data } } : parsed;
}
