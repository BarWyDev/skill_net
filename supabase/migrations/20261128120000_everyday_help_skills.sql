-- Everyday-help skills (roadmap S-22, FR-022): a seventh category with nine skills for
-- neighbour-to-neighbour help on an ordinary day.
--
--   * `skill_categories.used_in_crisis` marks whether a category takes part in crises. The six
--     older categories keep the default (true); the new one is false. Crisis use is marked on the
--     category and not derived from the matrix, because three older skills (`osoba-silna-fizycznie`,
--     `rezerwista`, `zolnierz-wot`) are in no crisis matrix either and must keep working as before.
--   * No everyday skill has a level, a row in `crisis_type_skills` or a row in `team_role_skills`.
--     The ranking, the coverage view and the teams read only those tables, so a crisis gives the
--     same result as before.
--   * `profile_is_matchable` ignores skills of a category with `used_in_crisis` off, so a profile
--     that holds only everyday skills is not matchable. `use_in_crisis` on such a skill is stored
--     and has no effect.
--   * The map and the courses need no change: both read the taxonomy and count any skill.
--
-- Slugs are permanent: help requests (S-24) will store them.
--
-- Expand only: one new column with a default, new rows, one replaced function with the same
-- signature. The code on `production` keeps working; until the promotion it shows the new category
-- with Polish names only. Push to production right before the promotion PR merges, not earlier.

alter table public.skill_categories add column used_in_crisis boolean not null default true;

comment on column public.skill_categories.used_in_crisis is
  'False for a category whose skills take no part in crises (everyday help). Read by profile_is_matchable and by the profile form.';

insert into public.skill_categories (slug, name_pl, sort, used_in_crisis) values
  ('codzienne', 'Pomoc codzienna', 7, false);

insert into public.skills (slug, category_slug, name_pl, has_level, sort) values
  ('zakupy', 'codzienne', 'Zakupy i drobne sprawunki', false, 1),
  ('odsniezanie', 'codzienne', 'Odśnieżanie', false, 2),
  ('prace-w-ogrodzie', 'codzienne', 'Prace w ogrodzie', false, 3),
  ('opieka-nad-zwierzeciem', 'codzienne', 'Opieka nad zwierzęciem', false, 4),
  ('towarzystwo-i-rozmowa', 'codzienne', 'Towarzystwo i rozmowa', false, 5),
  ('pomoc-przy-przeprowadzce', 'codzienne', 'Pomoc przy przeprowadzce', false, 6),
  ('drobne-naprawy', 'codzienne', 'Drobne naprawy domowe', false, 7),
  ('pomoc-z-telefonem-i-komputerem', 'codzienne', 'Pomoc z telefonem i komputerem', false, 8),
  ('pomoc-w-sprawach-urzedowych', 'codzienne', 'Pomoc w sprawach urzędowych', false, 9);

-- Crisis eligibility: as in 20261019120000, but the skill the resident lets crises use must also
-- belong to a category that takes part in crises. `create or replace` keeps the owner and the
-- grants. Security invoker, as before: clients already read `skills` and `skill_categories`.
create or replace function public.profile_is_matchable(p_user_id uuid)
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.user_id = p_user_id
      and p.location is not null
      and exists (
        select 1
        from public.profile_skills s
        join public.skills k on k.slug = s.skill_slug
        join public.skill_categories c on c.slug = k.category_slug
        where s.user_id = p.user_id
          and s.use_in_crisis
          and c.used_in_crisis
      )
      and not public.pause_active(p.paused_at, p.paused_until, now())
      and exists (select 1 from public.consent_events c where c.user_id = p.user_id)
  )
$$;
