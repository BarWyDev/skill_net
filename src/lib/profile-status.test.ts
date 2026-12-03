// The profile page's status line (roadmap S-22). Run with `npm run test:unit`.

import assert from "node:assert/strict";
import { test } from "node:test";

import { profileStatus } from "./profile-status.ts";
import type { ProfileSkillDTO, TaxonomyDTO } from "../types.ts";

const taxonomy: TaxonomyDTO = {
  categories: [
    { slug: "techniczne", name: "Techniczne", usedInCrisis: true },
    { slug: "codzienne", name: "Pomoc codzienna", usedInCrisis: false },
  ],
  skills: [
    { slug: "elektryk", categorySlug: "techniczne", name: "Elektryk", hasLevel: true },
    { slug: "zakupy", categorySlug: "codzienne", name: "Zakupy i drobne sprawunki", hasLevel: false },
    { slug: "odsniezanie", categorySlug: "codzienne", name: "Odśnieżanie", hasLevel: false },
  ],
};

const electrician: ProfileSkillDTO = { slug: "elektryk", level: 2, crisis: true };
const electricianOff: ProfileSkillDTO = { slug: "elektryk", level: 2, crisis: false };
const shopping: ProfileSkillDTO = { slug: "zakupy", level: null, crisis: true };
const snow: ProfileSkillDTO = { slug: "odsniezanie", level: null, crisis: true };

function status(skills: ProfileSkillDTO[], flags: { paused?: boolean; complete?: boolean; matchable?: boolean }) {
  return profileStatus({ paused: false, complete: true, matchable: false, ...flags, skills }, taxonomy);
}

test("paused: a pause wins over everything else", () => {
  assert.equal(status([electrician], { paused: true, matchable: false }), "paused");
  assert.equal(status([shopping], { paused: true }), "paused");
});

test("complete: a matchable profile, with or without everyday skills", () => {
  assert.equal(status([electrician], { matchable: true }), "complete");
  assert.equal(status([electrician, shopping], { matchable: true }), "complete");
});

test("noCrisisSkills: a crisis skill switched off", () => {
  assert.equal(status([electricianOff], {}), "noCrisisSkills");
});

test("noCrisisSkills: an everyday skill next to a crisis skill switched off", () => {
  assert.equal(status([shopping, electricianOff], {}), "noCrisisSkills");
});

test("everydayOnly: every skill belongs to a category that takes no part in crises", () => {
  assert.equal(status([shopping], {}), "everydayOnly");
  assert.equal(status([shopping, snow], {}), "everydayOnly");
});

test("incomplete: no location or no skill", () => {
  assert.equal(status([], { complete: false }), "incomplete");
  assert.equal(status([shopping], { complete: false }), "incomplete");
});

test("a skill the taxonomy does not list counts as a crisis skill", () => {
  assert.equal(status([shopping, { slug: "nieznana", level: null, crisis: true }], {}), "noCrisisSkills");
});
