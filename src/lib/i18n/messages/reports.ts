// Reporting content that breaks the community rules (roadmap S-23): the report form, the six
// reasons, every message for a code `report_content` raises, and the success notice, for three
// kinds of content: a neighbour course, a help request and an offer of help (S-24). The hint and
// the errors that name the item are keyed by kind (`ReportKind`). The keys of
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
    hint: {
      course:
        "Notatkę czyta tylko operator serwisu. Organizator nie dowie się, kto zgłosił kurs. Przy powodzie „Inny powód” notatka jest wymagana. Najwyżej {max} znaków, bez telefonu i adresu e-mail.",
      help_request:
        "Notatkę czyta tylko operator serwisu. Osoba prosząca o pomoc nie dowie się, kto zgłosił prośbę. Przy powodzie „Inny powód” notatka jest wymagana. Najwyżej {max} znaków, bez telefonu i adresu e-mail.",
      help_offer:
        "Zgłoszenie i notatkę czyta operator serwisu. Oferta od razu zniknie z Twojej listy. Przy powodzie „Inny powód” notatka jest wymagana. Najwyżej {max} znaków, bez telefonu i adresu e-mail.",
    },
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
    misleading: "Wprowadza w błąd albo jest czymś innym, niż podaje",
    other: "Inny powód",
  },
  errors: {
    not_authenticated: "Zaloguj się ponownie.",
    report_kind_invalid: "Tej treści nie można zgłosić.",
    report_reason_invalid: "Wybierz powód zgłoszenia z listy.",
    report_note_invalid: "Notatka może mieć najwyżej {max} znaków.",
    report_note_contact: "Notatka nie może zawierać telefonu ani adresu e-mail.",
    report_note_required: "Przy powodzie „Inny powód” napisz w notatce, co jest nie tak.",
    report_not_found: {
      course: "Nie znaleziono kursu, który chcesz zgłosić.",
      help_request: "Nie znaleziono prośby, którą chcesz zgłosić.",
      help_offer: "Nie znaleziono oferty, którą chcesz zgłosić.",
    },
    report_own: {
      course: "Nie możesz zgłosić własnego kursu.",
      help_request: "Nie możesz zgłosić własnej prośby.",
      help_offer: "Nie możesz zgłosić własnej oferty.",
    },
    report_already_sent: {
      course: "Ten kurs masz już zgłoszony. Zgłosisz go ponownie, gdy organizator zmieni jego treść.",
      help_request: "Tę prośbę masz już zgłoszoną. Zgłosisz ją ponownie, gdy jej autor zmieni treść.",
      help_offer: "Tę ofertę masz już zgłoszoną.",
    },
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
    hint: {
      course:
        "Only the site operator reads the note. The organiser will not learn who reported the course. The reason “Other reason” needs a note. At most {max} characters, with no phone number or email address.",
      help_request:
        "Only the site operator reads the note. The person asking for help will not learn who reported the request. The reason “Other reason” needs a note. At most {max} characters, with no phone number or email address.",
      help_offer:
        "The site operator reads the report and the note. The offer leaves your list at once. The reason “Other reason” needs a note. At most {max} characters, with no phone number or email address.",
    },
    rulesNote: "Report what breaks the rules.",
    rulesLink: "Community rules",
    submit: "Send report",
  },
  reasons: {
    paid_or_advert: "Paid service or advertising",
    personal_data: "Personal data or contact details in the text",
    offensive: "Offensive content or harassment",
    unsafe: "Unsafe or unlawful",
    misleading: "Misleading, or not what it claims to be",
    other: "Other reason",
  },
  errors: {
    not_authenticated: "Sign in again.",
    report_kind_invalid: "This content cannot be reported.",
    report_reason_invalid: "Choose a reason for the report from the list.",
    report_note_invalid: "The note can be at most {max} characters long.",
    report_note_contact: "The note must not contain a phone number or an email address.",
    report_note_required: "For “Other reason”, say in the note what is wrong.",
    report_not_found: {
      course: "The course you want to report was not found.",
      help_request: "The request you want to report was not found.",
      help_offer: "The offer you want to report was not found.",
    },
    report_own: {
      course: "You cannot report your own course.",
      help_request: "You cannot report your own request.",
      help_offer: "You cannot report your own offer.",
    },
    report_already_sent: {
      course: "You have already reported this course. You can report it again once the organiser changes its text.",
      help_request: "You have already reported this request. You can report it again once its author changes its text.",
      help_offer: "You have already reported this offer.",
    },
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
    hint: {
      course:
        "Примітку читає лише оператор сервісу. Організатор не дізнається, хто поскаржився на курс. Для причини «Інша причина» примітка обов’язкова. Щонайбільше {max} символів, без номера телефону й електронної адреси.",
      help_request:
        "Примітку читає лише оператор сервісу. Людина, яка просить про допомогу, не дізнається, хто поскаржився на прохання. Для причини «Інша причина» примітка обов’язкова. Щонайбільше {max} символів, без номера телефону й електронної адреси.",
      help_offer:
        "Скаргу і примітку читає оператор сервісу. Пропозиція одразу зникне з вашого списку. Для причини «Інша причина» примітка обов’язкова. Щонайбільше {max} символів, без номера телефону й електронної адреси.",
    },
    rulesNote: "Скаржтеся на те, що порушує правила.",
    rulesLink: "Правила спільноти",
    submit: "Надіслати скаргу",
  },
  reasons: {
    paid_or_advert: "Платна послуга або реклама",
    personal_data: "Особисті дані або контакти в тексті",
    offensive: "Образливий зміст або цькування",
    unsafe: "Небезпечне або незаконне",
    misleading: "Вводить в оману або є не тим, за що себе видає",
    other: "Інша причина",
  },
  errors: {
    not_authenticated: "Увійдіть ще раз.",
    report_kind_invalid: "На цей зміст не можна поскаржитися.",
    report_reason_invalid: "Виберіть причину скарги зі списку.",
    report_note_invalid: "Примітка може містити щонайбільше {max} символів.",
    report_note_contact: "Примітка не може містити номера телефону чи електронної адреси.",
    report_note_required: "Для причини «Інша причина» напишіть у примітці, що не так.",
    report_not_found: {
      course: "Курс, на який ви хочете поскаржитися, не знайдено.",
      help_request: "Прохання, на яке ви хочете поскаржитися, не знайдено.",
      help_offer: "Пропозицію, на яку ви хочете поскаржитися, не знайдено.",
    },
    report_own: {
      course: "Не можна поскаржитися на власний курс.",
      help_request: "Не можна поскаржитися на власне прохання.",
      help_offer: "Не можна поскаржитися на власну пропозицію.",
    },
    report_already_sent: {
      course: "Ви вже поскаржилися на цей курс. Поскаржитися знову можна буде, коли організатор змінить його текст.",
      help_request: "Ви вже поскаржилися на це прохання. Поскаржитися знову можна буде, коли автор змінить його текст.",
      help_offer: "Ви вже поскаржилися на цю пропозицію.",
    },
    report_rate_limited: "Можна надіслати щонайбільше 5 скарг за добу. Спробуйте пізніше.",
    invalid_form: "Неправильні дані форми.",
    generic: "Не вдалося надіслати скаргу. Спробуйте ще раз.",
  },
  notices: {
    sent: "Скаргу надіслано. Її прочитає оператор сервісу.",
  },
};

export const reports: Record<Locale, ReportMessages> = { pl, en, uk };
