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

/** The message for a code in `locale`, or `fallback`'s when the catalogue has no such code. */
export function reportMessage(locale: Locale, name: string | undefined, fallback: ErrorCode): string {
  const errors = reports[locale].errors;
  const known = name !== undefined && Object.hasOwn(errors, name) ? (name as ErrorCode) : fallback;
  return format(errors[known], MESSAGE_VALUES[known] ?? {});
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

/** Parses the report form of a course. Messages are in `locale` and safe to show. */
export function parseReportForm(form: FormData, locale: Locale): Parsed<ReportInput> {
  const result = reportSchema.safeParse({
    id: text(form, "id"),
    reason: text(form, "reason"),
    note: text(form, "note"),
  });
  if (!result.success) {
    return { success: false, message: reportMessage(locale, result.error.issues.at(0)?.message, "invalid_form") };
  }
  return { success: true, data: { itemId: result.data.id, reason: result.data.reason, note: result.data.note } };
}
