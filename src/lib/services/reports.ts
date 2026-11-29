import type { Database } from "@/db/database.types";
import type { Locale } from "@/lib/i18n/locale";
import type { ReportReason } from "@/lib/report-reasons";
import type { Result } from "@/lib/services/courses";
import type { SupabaseClient } from "@/lib/supabase";
import { reportMessage } from "@/lib/validation/reports";

// Never log input values here: a note can name a place or a person.

type ReportContentArgs = Database["public"]["Functions"]["report_content"]["Args"];

/** The kinds of content a resident can report. S-24 adds help requests. */
export type ReportKind = "course";

/**
 * Sends a report of one item. Every refusal of `report_content` comes back as a message in
 * `locale`.
 */
export async function reportContent(
  supabase: SupabaseClient,
  input: { kind: ReportKind; itemId: string; reason: ReportReason; note: string | null },
  locale: Locale,
): Promise<Result> {
  // The generated types mark every RPC argument non-null, but SQL accepts a null note.
  const args = {
    p_kind: input.kind,
    p_item_id: input.itemId,
    p_reason: input.reason,
    p_note: input.note,
  } as ReportContentArgs;
  const { error } = await supabase.rpc("report_content", args);
  return error ? { ok: false, message: reportMessage(locale, error.message, "generic") } : { ok: true };
}
