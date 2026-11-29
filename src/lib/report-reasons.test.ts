// The report reasons against the migration and the catalogue, as i18n/taxonomy.test.ts does for
// skills. Run with `npm run test:unit`.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

import { en, pl, uk } from "./i18n/messages/reports.ts";
import { REPORT_REASONS } from "./report-reasons.ts";

const MIGRATION = "20261129120000_content_reports.sql";

test("the list has the six reasons, with `other` last", () => {
  assert.equal(REPORT_REASONS.length, 6);
  assert.equal(new Set(REPORT_REASONS).size, 6);
  assert.equal(REPORT_REASONS.at(-1), "other");
});

test("every reason list in the migration is this list", () => {
  const sql = readFileSync(new URL(`../../supabase/migrations/${MIGRATION}`, import.meta.url), "utf8");
  // The two table checks, the column check on courses, and the tests in report_content and
  // operator_hide_content.
  const lists = [...sql.matchAll(/reason (?:not )?in \(([^)]+)\)/g)].map((match) =>
    [...match[1].matchAll(/'([a-z_]+)'/g)].map((slug) => slug[1]),
  );
  assert.equal(lists.length, 5);
  for (const list of lists) {
    assert.deepEqual(list, [...REPORT_REASONS]);
  }
});

test("the catalogue labels exactly these reasons, in the order of the form", () => {
  for (const messages of [pl, en, uk]) {
    assert.deepEqual(Object.keys(messages.reasons), [...REPORT_REASONS]);
  }
});
