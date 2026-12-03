import type { APIRoute } from "astro";
import { createClient } from "@/lib/supabase";
import { reportContent } from "@/lib/services/reports";
import { parseReportForm } from "@/lib/validation/reports";
import { redirectWithError } from "@/lib/flash";
import { auth } from "@/lib/i18n/messages/auth";

export const POST: APIRoute = async (context) => {
  const { locale } = context.locals;
  if (!context.locals.user) {
    return context.redirect("/auth/signin");
  }

  const supabase = createClient(context.request.headers, context.cookies);
  if (!supabase) {
    return redirectWithError(context, "/kursy", auth[locale].notConfigured);
  }

  const parsed = parseReportForm(await context.request.formData(), locale);
  if (!parsed.success) {
    return redirectWithError(context, "/kursy", parsed.message);
  }

  const result = await reportContent(supabase, { kind: "course", ...parsed.data }, locale);
  if (!result.ok) {
    return redirectWithError(context, "/kursy", result.message);
  }

  return context.redirect("/kursy?zgloszono=1");
};
