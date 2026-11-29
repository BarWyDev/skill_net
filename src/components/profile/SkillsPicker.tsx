import { FieldError } from "@/components/auth/FieldError";
import { format } from "@/lib/i18n/format";
import type { Locale } from "@/lib/i18n/locale";
import { profile } from "@/lib/i18n/messages/profile";
import { cn } from "@/lib/utils";
import type { SkillCategoryDTO, SkillDTO, SkillLevel } from "@/types";

const LEVELS: SkillLevel[] = [1, 2, 3];

/** Checked skills, keyed by slug; the value is the chosen level (null until chosen or for no-level skills). */
export type SelectedSkills = Record<string, SkillLevel | null>;

interface Props {
  locale: Locale;
  /** Names already in the request's language. */
  categories: SkillCategoryDTO[];
  skills: SkillDTO[];
  selected: SelectedSkills;
  /** Checked skills hidden from crises (V2). */
  crisisOff: ReadonlySet<string>;
  showMissingLevels: boolean;
  onToggle: (slug: string, checked: boolean) => void;
  onLevel: (slug: string, level: SkillLevel) => void;
  onCrisis: (slug: string, use: boolean) => void;
}

// A quiet toggle list: each category is a fieldset, each skill a square checkbox that fills with the
// signal accent. A checked skill opens an indented block underneath: its level radios on a
// full-width row when it has levels, then its "use in crisis" checkbox. A category that takes no
// part in crises (everyday help) shows a hint under its name instead, and its skills open nothing.
export function SkillsPicker({
  locale,
  categories,
  skills,
  selected,
  crisisOff,
  showMissingLevels,
  onToggle,
  onLevel,
  onCrisis,
}: Props) {
  const t = profile[locale].skills;
  const levelLabels: Record<SkillLevel, string> = { 1: t.level1, 2: t.level2, 3: t.level3 };
  return (
    <div className="space-y-8">
      {categories.map((category) => (
        <fieldset
          key={category.slug}
          className="min-w-0"
          aria-describedby={category.usedInCrisis ? undefined : `category-${category.slug}-hint`}
        >
          <legend className={cn("font-bold", category.usedInCrisis ? "mb-2" : "mb-1")}>{category.name}</legend>
          {!category.usedInCrisis && (
            <p id={`category-${category.slug}-hint`} className="text-ash mb-2 text-[0.9375rem] leading-relaxed">
              {t.everydayHint}
            </p>
          )}
          <ul className="grid gap-x-6 sm:grid-cols-2">
            {skills
              .filter((skill) => skill.categorySlug === category.slug)
              .map((skill) => {
                const checked = skill.slug in selected;
                const level = selected[skill.slug] ?? null;
                const missingLevel = showMissingLevels && checked && skill.hasLevel && level === null;
                const withLevels = checked && skill.hasLevel;
                const withDetails = checked && (skill.hasLevel || category.usedInCrisis);
                return (
                  <li key={skill.slug} className={cn(withLevels && "sm:col-span-2")}>
                    <label className="flex min-h-11 cursor-pointer items-center gap-4 py-1">
                      <input
                        type="checkbox"
                        checked={checked}
                        onChange={(e) => {
                          onToggle(skill.slug, e.target.checked);
                        }}
                        className="check"
                      />
                      <span className={cn(checked ? "text-chalk" : "text-ash")}>{skill.name}</span>
                    </label>

                    {withDetails && (
                      <div className={cn("mb-3 ml-3 border-l-2 pl-7", missingLevel ? "border-alarm" : "border-seam")}>
                        {withLevels && (
                          <fieldset
                            id={`level-${skill.slug}`}
                            aria-describedby={missingLevel ? `level-${skill.slug}-error` : undefined}
                          >
                            <legend className="sr-only">{format(t.levelLegend, { skill: skill.name })}</legend>
                            <div className="flex flex-wrap gap-x-6">
                              {LEVELS.map((value) => (
                                <label key={value} className="flex min-h-11 cursor-pointer items-center gap-3">
                                  <input
                                    type="radio"
                                    name={`level-${skill.slug}`}
                                    checked={level === value}
                                    aria-invalid={missingLevel || undefined}
                                    onChange={() => {
                                      onLevel(skill.slug, value);
                                    }}
                                    className="radio"
                                  />
                                  <span className="text-[0.9375rem]">{levelLabels[value]}</span>
                                </label>
                              ))}
                            </div>
                            {missingLevel && <FieldError id={`level-${skill.slug}-error`}>{t.chooseLevel}</FieldError>}
                          </fieldset>
                        )}
                        {category.usedInCrisis && (
                          <label className="flex min-h-11 cursor-pointer items-center gap-3">
                            <input
                              type="checkbox"
                              checked={!crisisOff.has(skill.slug)}
                              aria-label={format(t.useInCrisisFor, { skill: skill.name })}
                              onChange={(e) => {
                                onCrisis(skill.slug, e.target.checked);
                              }}
                              className="check"
                            />
                            <span className={cn("text-[0.9375rem]", crisisOff.has(skill.slug) && "text-ash")}>
                              {t.useInCrisis}
                            </span>
                          </label>
                        )}
                      </div>
                    )}
                  </li>
                );
              })}
          </ul>
        </fieldset>
      ))}
    </div>
  );
}
