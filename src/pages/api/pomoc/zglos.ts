import type { APIRoute } from "astro";
import { createClient } from "@/lib/supabase";
import { reportContent } from "@/lib/services/reports";
import { parseHelpReportForm } from "@/lib/validation/reports";
import { redirectWithError } from "@/lib/flash";
import { auth } from "@/lib/i18n/messages/auth";

export const POST: APIRoute = async (context) => {
  const { locale } = context.locals;
  if (!context.locals.user) {
    return context.redirect("/auth/signin");
  }

  const supabase = createClient(context.request.headers, context.cookies);
  if (!supabase) {
    return redirectWithError(context, "/pomoc", auth[locale].notConfigured);
  }

  const parsed = parseHelpReportForm(await context.request.formData(), locale);
  if (!parsed.success) {
    return redirectWithError(context, "/pomoc", parsed.message);
  }

  const result = await reportContent(supabase, parsed.data, locale);
  if (!result.ok) {
    return redirectWithError(context, "/pomoc", result.message);
  }

  return context.redirect("/pomoc?zgloszono=1");
};
