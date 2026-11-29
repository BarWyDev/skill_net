// Which status line the profile page shows (roadmap S-22). One pure function, so every state has a
// test. Relative and `import type` imports only, so `node:test` loads it.

import type { MyProfileDTO, TaxonomyDTO } from "../types.ts";

export type ProfileStatus = "paused" | "complete" | "noCrisisSkills" | "everydayOnly" | "incomplete";

/**
 * - `paused`: a pause is in effect;
 * - `complete`: a coordinator can find the resident in a crisis;
 * - `noCrisisSkills`: complete, and the resident holds a skill of a crisis category, but switched
 *   every one of them off for crises;
 * - `everydayOnly`: complete, and every skill belongs to a category that takes no part in crises;
 * - `incomplete`: no location or no skill.
 */
export function profileStatus(
  profile: Pick<MyProfileDTO, "paused" | "complete" | "matchable" | "skills">,
  taxonomy: TaxonomyDTO,
): ProfileStatus {
  if (profile.paused) return "paused";
  if (!profile.complete) return "incomplete";
  if (profile.matchable) return "complete";

  const everydayCategories = new Set(taxonomy.categories.filter((c) => !c.usedInCrisis).map((c) => c.slug));
  const everydaySkills = new Set(
    taxonomy.skills.filter((s) => everydayCategories.has(s.categorySlug)).map((s) => s.slug),
  );
  // A skill the taxonomy does not list counts as a crisis skill, so the resident reads the line
  // that tells them to act.
  const onlyEveryday = profile.skills.length > 0 && profile.skills.every((s) => everydaySkills.has(s.slug));
  return onlyEveryday ? "everydayOnly" : "noCrisisSkills";
}
