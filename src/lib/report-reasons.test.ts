// The report reasons against the migrations and the catalogue, as i18n/taxonomy.test.ts does for
// skills. Run with `npm run test:unit`.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

import { en, pl, uk } from "./i18n/messages/reports.ts";
import { REPORT_REASONS } from "./report-reasons.ts";

// Every migration that spells out the list, with the number of times it does. The count is part of
// the test: a list added without its reasons, or matched by nothing, fails here.
const MIGRATIONS = [
  // The two table checks, the column check on courses, and the tests in report_content and
  // operator_hide_content.
  ["20261129120000_content_reports.sql", 5],
  // The column checks on help_requests and help_offers.
  ["20261130120000_neighbour_help_requests.sql", 2],
  // The tests in the replaced report_content and operator_hide_content.
  ["20261130130000_help_request_reports.sql", 2],
] as const;

test("the list has the six reasons, with `other` last", () => {
  assert.equal(REPORT_REASONS.length, 6);
  assert.equal(new Set(REPORT_REASONS).size, 6);
  assert.equal(REPORT_REASONS.at(-1), "other");
});

test("every reason list in the migrations is this list", () => {
  for (const [migration, count] of MIGRATIONS) {
    const sql = readFileSync(new URL(`../../supabase/migrations/${migration}`, import.meta.url), "utf8");
    const lists = [...sql.matchAll(/reason (?:not )?in \(([^)]+)\)/g)].map((match) =>
      [...match[1].matchAll(/'([a-z_]+)'/g)].map((slug) => slug[1]),
    );
    assert.equal(lists.length, count, migration);
    for (const list of lists) {
      assert.deepEqual(list, [...REPORT_REASONS], migration);
    }
  }
});

test("the catalogue labels exactly these reasons, in the order of the form", () => {
  for (const messages of [pl, en, uk]) {
    assert.deepEqual(Object.keys(messages.reasons), [...REPORT_REASONS]);
  }
});
