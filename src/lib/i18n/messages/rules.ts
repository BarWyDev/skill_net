// The community rules page (/zasady), roadmap S-23. Polish is the shape; `en` and `uk` are typed as
// it. Relative imports only, so `node:test` loads it.
//
// Each rule answers one reason of the report form (src/lib/report-reasons.ts), so a report always
// points at a rule; the reason "other" has none. The rules are information: nobody accepts them
// with a checkbox, and they are not tied to the consent version.
// The Ukrainian text waits for a native reader (Open Roadmap Question 13).

import type { Locale } from "../locale.ts";

export const pl = {
  title: "Zasady społeczności — SkillNet",
  description:
    "Zasady pomocy sąsiedzkiej i kursów w SkillNet, wskazówki, jak bezpiecznie spotkać się z nieznajomym, oraz jak zgłosić treść, która łamie zasady.",
  heading: "Zasady społeczności",
  intro:
    "SkillNet opiera się na zaufaniu między sąsiadami. Te zasady dotyczą wszystkiego, co mieszkańcy piszą w serwisie, czyli dziś kursów sąsiedzkich.",
  rules: {
    heading: "Zasady",
    items: [
      "Pomoc i kursy są bezpłatne. Nie ogłaszamy tu płatnych usług, reklam ani zbiórek pieniędzy.",
      "W tytule i opisie nie podajemy danych osobowych: imienia i nazwiska, adresu, telefonu ani adresu e-mail. Miejsce i termin wpisujemy tylko w szczegółach spotkania, które widzą osoby zapisane.",
      "Odnosimy się do siebie z szacunkiem. Nie ma tu miejsca na obrażanie, dyskryminację ani nękanie.",
      "Proponujemy tylko to, co jest bezpieczne i zgodne z prawem.",
      "Ogłoszenie mówi, czym jest. Kurs jest kursem, a jego opis nie wprowadza w błąd.",
    ],
  },
  safety: {
    heading: "Bezpieczne spotkanie z nieznajomym",
    intro:
      "SkillNet nie sprawdza tożsamości mieszkańców. Zanim spotkasz się z kimś, kogo nie znasz, zadbaj o swoje bezpieczeństwo.",
    items: [
      "Na pierwsze spotkanie umów się w miejscu publicznym, na przykład w świetlicy, bibliotece albo kawiarni.",
      "Powiedz komuś bliskiemu, dokąd idziesz i kiedy wrócisz.",
      "Nie przekazuj pieniędzy ani dokumentów.",
      "Na pierwsze spotkanie nie idź w pojedynkę do mieszkania nieznajomej osoby i nie zapraszaj jej do siebie.",
      "Jeśli coś Cię niepokoi, zakończ spotkanie i wyjdź. Nie musisz się tłumaczyć.",
      "W nagłym wypadku zadzwoń pod numer alarmowy 112.",
    ],
  },
  reporting: {
    heading: "Zgłaszanie treści",
    items: [
      "Przy każdym kursie na liście „W okolicy” i w „Moje zapisy” znajdziesz przycisk „Zgłoś”. Wybierasz powód z listy i możesz dopisać krótką notatkę.",
      "Zgłoszenia czyta wyłącznie operator serwisu.",
      "Kurs zgłoszony przez trzy osoby znika z listy do czasu decyzji operatora.",
      "Organizator nie dowiaduje się, kto zgłosił kurs, i nie widzi notatki. Widzi tylko, że kurs jest ukryty, oraz powód z listy.",
    ],
  },
  operator: {
    heading: "Co robi operator",
    items: [
      "Operator czyta zgłoszenia i decyduje: ukrywa kurs, który łamie zasady, albo przywraca go, gdy zgłoszenia były bezzasadne.",
      "Jeśli operator ukrył Twój kurs, zobaczysz powód w „Moje kursy”. Możesz poprawić kurs albo go usunąć. Po poprawce kurs wraca na listę dopiero wtedy, gdy przywróci go operator.",
      "Osoby zapisane na ukryty kurs przestają widzieć szczegóły spotkania.",
    ],
  },
};

export type RulesMessages = typeof pl;

export const en: RulesMessages = {
  title: "Community rules — SkillNet",
  description:
    "The rules of neighbour help and courses on SkillNet, advice on meeting a stranger safely, and how to report content that breaks the rules.",
  heading: "Community rules",
  intro:
    "SkillNet rests on trust between neighbours. These rules cover everything residents write on the site, which today means neighbour courses.",
  rules: {
    heading: "The rules",
    items: [
      "Help and courses are free. This is no place for paid services, advertising or collections of money.",
      "A title and a description hold no personal data: no full name, address, phone number or email address. The place and time go only in the meeting details, which people who signed up can see.",
      "We treat each other with respect. There is no room here for insults, discrimination or harassment.",
      "We offer only what is safe and lawful.",
      "A listing says what it is. A course is a course, and its description does not mislead.",
    ],
  },
  safety: {
    heading: "Meeting a stranger safely",
    intro:
      "SkillNet does not check who residents are. Before you meet someone you do not know, look after your own safety.",
    items: [
      "Arrange a first meeting in a public place, such as a community room, a library or a café.",
      "Tell someone close to you where you are going and when you will be back.",
      "Do not hand over money or documents.",
      "For a first meeting, do not go alone to a stranger’s home and do not invite them to yours.",
      "If something worries you, end the meeting and leave. You owe no explanation.",
      "In an emergency, call 112.",
    ],
  },
  reporting: {
    heading: "Reporting content",
    items: [
      "Every course in the “Nearby” list and in “My sign-ups” has a “Report” button. You pick a reason from a list and may add a short note.",
      "Only the site’s operator reads reports.",
      "A course reported by three people leaves the list until the operator decides.",
      "The organiser does not learn who reported the course and does not see the note. They see only that the course is hidden, and the reason from the list.",
    ],
  },
  operator: {
    heading: "What the operator does",
    items: [
      "The operator reads reports and decides: hides a course that breaks the rules, or restores it when the reports were unfounded.",
      "If the operator hid your course, you will see the reason in “My courses”. You can correct the course or delete it. After a correction the course returns to the list only once the operator restores it.",
      "People signed up for a hidden course no longer see the meeting details.",
    ],
  },
};

export const uk: RulesMessages = {
  title: "Правила спільноти — SkillNet",
  description:
    "Правила сусідської допомоги та курсів у SkillNet, поради, як безпечно зустрітися з незнайомою людиною, і як повідомити про вміст, що порушує правила.",
  heading: "Правила спільноти",
  intro:
    "SkillNet тримається на довірі між сусідами. Ці правила стосуються всього, що мешканці пишуть на сайті, тобто сьогодні сусідських курсів.",
  rules: {
    heading: "Правила",
    items: [
      "Допомога і курси безплатні. Тут не місце платним послугам, рекламі чи збору грошей.",
      "У назві й описі немає персональних даних: імені та прізвища, адреси, номера телефону чи електронної адреси. Місце і час вказуємо лише в деталях зустрічі, які бачать записані люди.",
      "Ми ставимося одне до одного з повагою. Тут немає місця образам, дискримінації чи цькуванню.",
      "Пропонуємо лише те, що безпечне і законне.",
      "Оголошення каже, чим воно є. Курс є курсом, а його опис не вводить в оману.",
    ],
  },
  safety: {
    heading: "Безпечна зустріч із незнайомою людиною",
    intro:
      "SkillNet не перевіряє особу мешканців. Перш ніж зустрітися з кимось, кого ви не знаєте, подбайте про свою безпеку.",
    items: [
      "Першу зустріч призначайте в громадському місці, наприклад у клубі, бібліотеці чи кав’ярні.",
      "Скажіть близькій людині, куди ви йдете і коли повернетеся.",
      "Не передавайте грошей чи документів.",
      "На першу зустріч не йдіть наодинці до помешкання незнайомої людини і не запрошуйте її до себе.",
      "Якщо щось вас непокоїть, завершіть зустріч і йдіть. Ви не мусите нічого пояснювати.",
      "У надзвичайній ситуації телефонуйте на номер 112.",
    ],
  },
  reporting: {
    heading: "Повідомлення про вміст",
    items: [
      "Біля кожного курсу в списку «Поблизу» і в розділі «Мої записи» є кнопка «Поскаржитися». Ви обираєте причину зі списку і можете додати коротку нотатку.",
      "Скарги читає лише оператор сайту.",
      "Курс, на який поскаржилися троє людей, зникає зі списку до рішення оператора.",
      "Організатор не дізнається, хто поскаржився на курс, і не бачить нотатки. Він бачить лише те, що курс приховано, і причину зі списку.",
    ],
  },
  operator: {
    heading: "Що робить оператор",
    items: [
      "Оператор читає скарги і вирішує: приховує курс, який порушує правила, або відновлює його, якщо скарги були безпідставні.",
      "Якщо оператор приховав ваш курс, ви побачите причину в розділі «Мої курси». Ви можете виправити курс або видалити його. Після виправлення курс повертається до списку лише тоді, коли його відновить оператор.",
      "Люди, записані на прихований курс, більше не бачать деталей зустрічі.",
    ],
  },
};

export const rules: Record<Locale, RulesMessages> = { pl, en, uk };
