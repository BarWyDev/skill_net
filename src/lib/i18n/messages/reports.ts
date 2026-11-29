// Reporting content that breaks the community rules (roadmap S-23): the report form, the six
// reasons, every message for a code `report_content` raises, and the success notice. Today the
// only content is a neighbour course; S-24 reuses this catalogue for help requests. The keys of
// `reasons` are the slugs of src/lib/report-reasons.ts, and the keys of `errors` are the codes the
// database raises and the text rule returns (src/lib/course-text.ts). Polish is the shape; `en`
// and `uk` are typed as it. Relative imports only, so `node:test` loads it.
//
// The Ukrainian text waits for a native reader (Open Roadmap Question 13).

import type { Locale } from "../locale.ts";

export const pl = {
  form: {
    summary: "Zgłoś",
    reported: "Zgłoszone",
    reason: "Powód",
    choose: "Wybierz…",
    note: "Notatka",
    optional: "(opcjonalnie)",
    hint: "Notatkę czyta tylko operator serwisu. Organizator nie dowie się, kto zgłosił kurs. Przy powodzie „Inny powód” notatka jest wymagana. Najwyżej {max} znaków, bez telefonu i adresu e-mail.",
    /** Followed by the link `rulesLink` to /zasady. */
    rulesNote: "Zgłaszaj to, co łamie zasady.",
    rulesLink: "Zasady społeczności",
    submit: "Wyślij zgłoszenie",
  },
  reasons: {
    paid_or_advert: "Płatna usługa lub reklama",
    personal_data: "Dane osobowe lub kontakt w treści",
    offensive: "Treść obraźliwa lub nękanie",
    unsafe: "Niebezpieczne lub niezgodne z prawem",
    misleading: "To nie jest kurs albo wprowadza w błąd",
    other: "Inny powód",
  },
  errors: {
    not_authenticated: "Zaloguj się ponownie.",
    report_kind_invalid: "Tej treści nie można zgłosić.",
    report_reason_invalid: "Wybierz powód zgłoszenia z listy.",
    report_note_invalid: "Notatka może mieć najwyżej {max} znaków.",
    report_note_contact: "Notatka nie może zawierać telefonu ani adresu e-mail.",
    report_note_required: "Przy powodzie „Inny powód” napisz w notatce, co jest nie tak.",
    report_not_found: "Nie znaleziono kursu, który chcesz zgłosić.",
    report_own: "Nie możesz zgłosić własnego kursu.",
    report_already_sent: "Ten kurs masz już zgłoszony. Zgłosisz go ponownie, gdy organizator zmieni jego treść.",
    report_rate_limited: "Możesz wysłać najwyżej 5 zgłoszeń na dobę. Spróbuj później.",
    invalid_form: "Nieprawidłowe dane formularza.",
    generic: "Nie udało się wysłać zgłoszenia. Spróbuj ponownie.",
  },
  notices: {
    sent: "Zgłoszenie wysłane. Przeczyta je operator serwisu.",
  },
};

export type ReportMessages = typeof pl;

export const en: ReportMessages = {
  form: {
    summary: "Report",
    reported: "Reported",
    reason: "Reason",
    choose: "Choose…",
    note: "Note",
    optional: "(optional)",
    hint: "Only the site operator reads the note. The organiser will not learn who reported the course. The reason “Other reason” needs a note. At most {max} characters, with no phone number or email address.",
    rulesNote: "Report what breaks the rules.",
    rulesLink: "Community rules",
    submit: "Send report",
  },
  reasons: {
    paid_or_advert: "Paid service or advertising",
    personal_data: "Personal data or contact details in the text",
    offensive: "Offensive content or harassment",
    unsafe: "Unsafe or unlawful",
    misleading: "Not a course, or misleading",
    other: "Other reason",
  },
  errors: {
    not_authenticated: "Sign in again.",
    report_kind_invalid: "This content cannot be reported.",
    report_reason_invalid: "Choose a reason for the report from the list.",
    report_note_invalid: "The note can be at most {max} characters long.",
    report_note_contact: "The note must not contain a phone number or an email address.",
    report_note_required: "For “Other reason”, say in the note what is wrong.",
    report_not_found: "The course you want to report was not found.",
    report_own: "You cannot report your own course.",
    report_already_sent:
      "You have already reported this course. You can report it again once the organiser changes its text.",
    report_rate_limited: "You can send at most 5 reports in 24 hours. Try again later.",
    invalid_form: "Invalid form data.",
    generic: "The report could not be sent. Try again.",
  },
  notices: {
    sent: "Report sent. The site operator will read it.",
  },
};

export const uk: ReportMessages = {
  form: {
    summary: "Поскаржитися",
    reported: "Скаргу надіслано",
    reason: "Причина",
    choose: "Виберіть…",
    note: "Примітка",
    optional: "(необов’язково)",
    hint: "Примітку читає лише оператор сервісу. Організатор не дізнається, хто поскаржився на курс. Для причини «Інша причина» примітка обов’язкова. Щонайбільше {max} символів, без номера телефону й електронної адреси.",
    rulesNote: "Скаржтеся на те, що порушує правила.",
    rulesLink: "Правила спільноти",
    submit: "Надіслати скаргу",
  },
  reasons: {
    paid_or_advert: "Платна послуга або реклама",
    personal_data: "Особисті дані або контакти в тексті",
    offensive: "Образливий зміст або цькування",
    unsafe: "Небезпечне або незаконне",
    misleading: "Це не курс або вводить в оману",
    other: "Інша причина",
  },
  errors: {
    not_authenticated: "Увійдіть ще раз.",
    report_kind_invalid: "На цей зміст не можна поскаржитися.",
    report_reason_invalid: "Виберіть причину скарги зі списку.",
    report_note_invalid: "Примітка може містити щонайбільше {max} символів.",
    report_note_contact: "Примітка не може містити номера телефону чи електронної адреси.",
    report_note_required: "Для причини «Інша причина» напишіть у примітці, що не так.",
    report_not_found: "Курс, на який ви хочете поскаржитися, не знайдено.",
    report_own: "Не можна поскаржитися на власний курс.",
    report_already_sent:
      "Ви вже поскаржилися на цей курс. Поскаржитися знову можна буде, коли організатор змінить його текст.",
    report_rate_limited: "Можна надіслати щонайбільше 5 скарг за добу. Спробуйте пізніше.",
    invalid_form: "Неправильні дані форми.",
    generic: "Не вдалося надіслати скаргу. Спробуйте ще раз.",
  },
  notices: {
    sent: "Скаргу надіслано. Її прочитає оператор сервісу.",
  },
};

export const reports: Record<Locale, ReportMessages> = { pl, en, uk };
