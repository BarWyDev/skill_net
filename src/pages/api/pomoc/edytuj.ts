import type { APIRoute } from "astro";
import { createClient } from "@/lib/supabase";
import { updateHelpRequest } from "@/lib/services/help";
import { parseUpdateHelpForm } from "@/lib/validation/help";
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

  const parsed = parseUpdateHelpForm(await context.request.formData(), locale);
  if (!parsed.success) {
    return redirectWithError(context, "/pomoc", parsed.message);
  }

  const result = await updateHelpRequest(supabase, parsed.data, locale);
  if (!result.ok) {
    return redirectWithError(context, "/pomoc", result.message);
  }

  return context.redirect("/pomoc?zapisano=1");
};
