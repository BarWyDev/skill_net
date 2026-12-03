-- Everyday-help skills guarantees (roadmap S-22, FR-022): the seed (a seventh category that takes
-- no part in crises, nine skills without a level), no everyday skill in a crisis matrix or a team
-- template, the level rule, the matching rule, an unchanged crisis ranking and coverage, the map
-- thresholds for the new category, and a course tied to an everyday skill.
-- Run with `npm run test:db`. Everything is rolled back at the end.

begin;
create extension if not exists pgtap with schema extensions;

select plan(18);

-- ---------------------------------------------------------------------------
-- Fixtures (as postgres: bypasses RLS, triggers still apply)
-- ---------------------------------------------------------------------------

delete from public.profiles;
delete from public.skills_density_cells;
delete from public.skills_density_refreshes;
update public.skills_density_config set noise_amplitude = 0;

-- K: coordinator. Residents in central Kraków, all at the same point:
--   1: elektryk (2)
--   2: elektryk (2) and all nine everyday skills
--   3: zakupy only
--   4: zakupy, and elektryk (2) with crisis use off
insert into auth.users (id, email) values
  ('cccccccc-0000-0000-0000-000000000022', 'coord@everyday.test.local');

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'u' || i || '@everyday.test.local'
from generate_series(1, 4) as i;

insert into public.user_roles (user_id, role, granted_by) values
  ('cccccccc-0000-0000-0000-000000000022', 'coordinator', 'test');

insert into public.consent_events (user_id, version, source)
select u.id, '2026-10-06', 'signup'
from auth.users u
where not exists (select 1 from public.consent_events c where c.user_id = u.id);

insert into public.profiles (user_id, location_source, location)
select
  ('00000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
  'pin',
  extensions.st_setsrid(extensions.st_makepoint(19.9366, 50.0614), 4326)::extensions.geography
from generate_series(1, 4) as i;

insert into public.profile_skills (user_id, skill_slug, level) values
  ('00000000-0000-0000-0000-000000000001', 'elektryk', 2),
  ('00000000-0000-0000-0000-000000000002', 'elektryk', 2),
  ('00000000-0000-0000-0000-000000000003', 'zakupy', null),
  ('00000000-0000-0000-0000-000000000004', 'zakupy', null),
  ('00000000-0000-0000-0000-000000000004', 'elektryk', 2);

insert into public.profile_skills (user_id, skill_slug, level)
select '00000000-0000-0000-0000-000000000002', k.slug, null
from public.skills k
where k.category_slug = 'codzienne';

update public.profile_skills set use_in_crisis = false
where user_id = '00000000-0000-0000-0000-000000000004' and skill_slug = 'elektryk';

-- The 2 km square (EPSG:2180) of central Kraków. Map fixture squares are offsets (dx, dy) from it.
create temp table base as
select
  floor(extensions.st_x(g) / 2000)::integer as sx,
  floor(extensions.st_y(g) / 2000)::integer as sy
from (
  select extensions.st_transform(extensions.st_setsrid(extensions.st_makepoint(19.9366, 50.0614), 4326), 2180) as g
) as k;

create temp table ids (name text primary key, user_id uuid not null);
grant select on ids to authenticated;

-- Adds n residents with one everyday skill to square (dx, dy): accounts 30 days old, confirmed and
-- consented, so the map counts them and a course is open to them. A name labels the first one.
create function pg_temp.add_people(p_dx integer, p_dy integer, p_n integer, p_skill text, p_name text default null)
returns void
language plpgsql as $$
declare
  v_ids uuid[];
begin
  select array_agg(gen_random_uuid()) into v_ids from generate_series(1, p_n);

  insert into auth.users (id, email, created_at, email_confirmed_at)
  select id, id || '@everyday.test.local', now() - interval '30 days', now() - interval '30 days'
  from unnest(v_ids) as id;

  insert into public.consent_events (user_id, version, source)
  select id, '2026-10-06', 'signup' from unnest(v_ids) as id;

  insert into public.profiles (user_id, location_source, location)
  select
    id,
    'pin',
    extensions.st_transform(
      extensions.st_setsrid(
        extensions.st_makepoint((b.sx + p_dx) * 2000 + 250, (b.sy + p_dy) * 2000 + 250),
        2180
      ),
      4326
    )::extensions.geography
  from unnest(v_ids) as id cross join base b;

  insert into public.profile_skills (user_id, skill_slug, level)
  select id, p_skill, null from unnest(v_ids) as id;

  if p_name is not null then
    insert into ids (name, user_id) values (p_name, v_ids[1]);
  end if;
end;
$$;

-- The band of square (dx, dy) in a view ('' for all skills), or null when it is hidden.
create function pg_temp.band_at(p_category text, p_dx integer, p_dy integer) returns smallint
language sql as $$
  select band
  from public.get_skills_density(nullif(p_category, '')) d
  cross join base b
  where floor(
          extensions.st_x(
            extensions.st_centroid(
              extensions.st_transform(extensions.st_setsrid(extensions.st_geomfromgeojson(d.cell::text), 4326), 2180)
            )
          ) / 2000
        )::integer = b.sx + p_dx
    and floor(
          extensions.st_y(
            extensions.st_centroid(
              extensions.st_transform(extensions.st_setsrid(extensions.st_geomfromgeojson(d.cell::text), 4326), 2180)
            )
          ) / 2000
        )::integer = b.sy + p_dy
$$;

-- (4, 0): ten residents with only an everyday skill. (6, 0): nine. Both are far outside the
-- 1 km crises below.
select pg_temp.add_people(4, 0, 10, 'zakupy', 'organiser');
select pg_temp.add_people(6, 0, 9, 'odsniezanie');

create temp table crisis_ids (name text primary key, id uuid);
create temp table coverage (crisis_type text, skill_slug text);
grant select, insert on crisis_ids, coverage to authenticated;

-- ---------------------------------------------------------------------------
-- Seed
-- ---------------------------------------------------------------------------

select is(
  (select array[sort::integer, used_in_crisis::integer] from public.skill_categories where slug = 'codzienne'),
  array[7, 0],
  'seed: the everyday category is seventh and takes no part in crises'
);
select is(
  (select count(*) from public.skill_categories where used_in_crisis),
  6::bigint,
  'seed: the six older categories still take part in crises'
);
select is(
  (select array[count(*), count(*) filter (where not has_level)] from public.skills where category_slug = 'codzienne'),
  array[9::bigint, 9::bigint],
  'seed: nine everyday skills, none with a level'
);
select is(
  (
    select count(*)
    from public.crisis_type_skills m
    join public.skills k on k.slug = m.skill_slug
    where k.category_slug = 'codzienne'
  ),
  0::bigint,
  'no_crisis_weight: no everyday skill is in a crisis matrix'
);
select is(
  (
    select count(*)
    from public.team_role_skills r
    join public.skills k on k.slug = r.skill_slug
    where k.category_slug = 'codzienne'
  ),
  0::bigint,
  'no_crisis_weight: no everyday skill is in a team template'
);

-- ---------------------------------------------------------------------------
-- Level rule
-- ---------------------------------------------------------------------------

select throws_ok(
  $$ insert into public.profile_skills (user_id, skill_slug, level)
     values ('00000000-0000-0000-0000-000000000001', 'odsniezanie', 2) $$,
  'P0001',
  'level_not_applicable',
  'level_rule: an everyday skill saved with a level raises level_not_applicable'
);

-- ---------------------------------------------------------------------------
-- Matching rule
-- ---------------------------------------------------------------------------

select is(
  public.profile_is_matchable('00000000-0000-0000-0000-000000000003'),
  false,
  'matchable: a profile with only everyday skills is not matchable'
);
select is(
  public.profile_is_matchable('00000000-0000-0000-0000-000000000002'),
  true,
  'matchable: an everyday skill next to a crisis skill keeps the profile matchable'
);
select is(
  public.profile_is_matchable('00000000-0000-0000-0000-000000000004'),
  false,
  'matchable: an everyday skill next to a crisis skill switched off is not matchable'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

select is(
  public.profile_is_matchable('00000000-0000-0000-0000-000000000003'),
  false,
  'matchable: a resident can run the rule on their own profile (security invoker reads the category flag)'
);

-- ---------------------------------------------------------------------------
-- Ranking and coverage, for every crisis type (as the coordinator)
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub":"cccccccc-0000-0000-0000-000000000022","role":"authenticated"}', true);

insert into crisis_ids
select t.slug, public.activate_crisis(t.slug, 'pin', null, 50.0614, 19.9366, 1, 'Testowa aktywacja kryzysu')
from (select slug from public.crisis_types order by slug limit 3) as t;

-- A coordinator may activate three crises an hour: age the first three out of the throttle.
reset role;
update public.crises set activated_at = activated_at - interval '2 hours';
set local role authenticated;

insert into crisis_ids
select t.slug, public.activate_crisis(t.slug, 'pin', null, 50.0614, 19.9366, 1, 'Testowa aktywacja kryzysu')
from (select slug from public.crisis_types order by slug offset 3) as t;

insert into coverage
select c.name, g.skill_slug
from crisis_ids c
cross join lateral public.get_crisis_coverage(c.id) as g;

reset role;

select is(
  (select count(*) from crisis_ids),
  (select count(*) from public.crisis_types),
  'ranking: a crisis of every type was activated'
);
select is(
  (select count(*) from public.crisis_matches a
   join public.crisis_matches b on b.crisis_id = a.crisis_id and b.score = a.score and b.rank = a.rank
   where a.user_id = '00000000-0000-0000-0000-000000000001'
     and b.user_id = '00000000-0000-0000-0000-000000000002'),
  (select count(*) from public.crisis_matches where user_id = '00000000-0000-0000-0000-000000000001'),
  'ranking: nine everyday skills do not change a resident''s score or rank in any crisis type'
);
select ok(
  (select count(*) from public.crisis_matches where user_id = '00000000-0000-0000-0000-000000000001') > 0,
  'ranking: the electrician is matched in at least one crisis type'
);
select is(
  (
    select count(*)
    from public.crisis_matches m
    cross join lateral jsonb_array_elements(m.matched_skills) as e(skill)
    join public.skills k on k.slug = e.skill ->> 'slug'
    where k.category_slug = 'codzienne'
  ),
  0::bigint,
  'ranking: matched_skills lists no everyday skill'
);
select is(
  (
    select count(*) from public.crisis_matches
    where user_id in ('00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000004')
  ),
  0::bigint,
  'ranking: residents inside the radius with no crisis skill in use have no row'
);
select is(
  (
    select count(*)
    from coverage v
    join public.skills k on k.slug = v.skill_slug
    where k.category_slug = 'codzienne'
  ),
  0::bigint,
  'coverage: get_crisis_coverage returns no everyday skill for any crisis type'
);

-- ---------------------------------------------------------------------------
-- Map
-- ---------------------------------------------------------------------------

select is(
  array[
    pg_temp.band_at('codzienne', 4, 0) is not null,
    pg_temp.band_at('', 4, 0) is not null,
    pg_temp.band_at('codzienne', 6, 0) is not null,
    pg_temp.band_at('', 6, 0) is not null
  ],
  array[true, true, false, true],
  'map: ten residents with only everyday skills show in the category and in all skills; nine show only in all skills'
);

-- ---------------------------------------------------------------------------
-- Courses
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config(
  'request.jwt.claims',
  format('{"sub":"%s","role":"authenticated"}', (select user_id from ids where name = 'organiser')),
  true
);

select lives_ok(
  $$ select public.create_course(
       'zakupy',
       'Zakupy dla sąsiada krok po kroku',
       'Pokażę, jak zamówić zakupy z dostawą i jak pomóc w tym starszej osobie.',
       60,
       null,
       'Świetlica osiedlowa, wejście od podwórka'
     ) $$,
  'courses: an eligible resident creates a course tied to an everyday skill'
);

reset role;

select * from finish();
rollback;
