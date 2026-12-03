// The reasons a resident can give when reporting content (roadmap S-23), in the order of the form,
// with `other` last. The same slugs are in the check constraints of the content reports migration
// and are the keys of `reasons` in the reports catalogue; report-reasons.test.ts compares all
// three. The slugs are permanent. Relative imports only, so `node:test` can load it.

export const REPORT_REASONS = [
  "paid_or_advert",
  "personal_data",
  "offensive",
  "unsafe",
  "misleading",
  "other",
] as const;

export type ReportReason = (typeof REPORT_REASONS)[number];
