-- Local demo data (roadmap S-03): about 500 synthetic residents around Kraków.
--
-- LOCAL ONLY. `npx supabase db reset` loads this file after the migrations; `supabase db push`
-- never runs seeds, so production never sees it. `setseed` makes every reset produce the same
-- residents, so the demo and the performance check are reproducible.
--   * accounts use `@seed.skillnet.test` emails and have no password, so nobody can sign in;
--   * accounts carry the current S-05 `consent_version` like a real sign-up (the trigger refuses
--     a retired one), so the trigger records their consent and they stay matchable;
--   * pins lie within about 15 km of the 31-001 centroid and go through the profile trigger,
--     so they are coarsened like real ones. The radius is uniform (not area-uniform), so the
--     centre is denser and the S-11 density map shows all three bands;
--   * each resident has 1–4 distinct crisis skills, with a level only where the skill has one.
--     The draw skips categories that take no part in crises, so adding such a category never
--     shifts the random() sequence and every resident keeps the same crisis skills;
--   * about 40% also have one or two everyday-help skills (S-22), so the map's seventh filter
--     shows squares;
--   * about 85% declare availability (common weekly patterns plus some random grids), so the
--     ranked list shows every badge state;
--   * about 70% have a phone. Every number is `+48000` plus 6 digits: Polish numbering never
--     assigns the `0` prefix, so a seed number can never reach a real person, and
--     `save_my_profile` and S-07 verification both reject it;
--   * accounts are 30 days old with a confirmed email, so the density map counts them (it skips
--     accounts younger than 14 days or unconfirmed, see the density k-anonymity migration);
--   * no coordinator is created: grant the role to your own local account (see README).

select setseed(0.42);

create temp table seed_residents on commit drop as
select
  i,
  md5('skillnet-seed-' || i)::uuid as user_id,
  15000 * random() as r,
  2 * pi() * random() as theta,
  1 + floor(random() * 4)::integer as skill_count
from generate_series(1, 500) as i;

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at, email_confirmed_at,
  confirmation_token, recovery_token, email_change_token_new, email_change
)
select
  '00000000-0000-0000-0000-000000000000',
  user_id,
  'authenticated',
  'authenticated',
  'mieszkaniec-' || lpad(i::text, 3, '0') || '@seed.skillnet.test',
  '',
  '{"provider":"email","providers":["email"]}',
  '{"consent_version":"2026-11-30"}',
  now() - interval '30 days',
  now() - interval '30 days',
  now() - interval '30 days',
  '', '', '', ''
from seed_residents
on conflict (id) do nothing;

-- 31-001 centroid in EPSG:2180: (567095.1, 243737.0).
insert into public.profiles (user_id, location_source, location)
select
  user_id,
  'pin',
  extensions.st_transform(
    extensions.st_setsrid(
      extensions.st_makepoint(567095.1 + r * cos(theta), 243737.0 + r * sin(theta)),
      2180
    ),
    4326
  )::extensions.geography
from seed_residents
on conflict (user_id) do nothing;

insert into public.profile_skills (user_id, skill_slug, level)
select
  s.user_id,
  k.slug,
  case when k.has_level then 1 + floor(random() * 3)::smallint end
from seed_residents s
cross join lateral (
  select sk.slug, sk.has_level
  from public.skills sk
  where sk.category_slug in (select c.slug from public.skill_categories c where c.used_in_crisis)
  order by random() + 0 * s.i, sk.slug
  limit s.skill_count
) as k
on conflict (user_id, skill_slug) do nothing;

-- Availability and phone presence come from per-resident hashes, not random(), so they are
-- deterministic without shifting the random() sequence behind the pins and skills above.
-- Masks (see the S-06 migration): weekday evenings 559240, weekends all day 267386880,
-- weekday rano+popołudnie 419430, always 268435455.
create temp table seed_extras on commit drop as
select
  s.user_id,
  s.i,
  ('x' || substr(md5('skillnet-seed-availability-' || s.i), 1, 7))::bit(28)::integer % 100 as pattern,
  ('x' || substr(md5('skillnet-seed-grid-' || s.i), 1, 7))::bit(28)::integer as grid,
  ('x' || substr(md5('skillnet-seed-phone-' || s.i), 1, 7))::bit(28)::integer % 10 as phone_bucket,
  ('x' || substr(md5('skillnet-seed-everyday-' || s.i), 1, 7))::bit(28)::integer % 100 as everyday_bucket,
  ('x' || substr(md5('skillnet-seed-everyday-pick-' || s.i), 1, 7))::bit(28)::integer as everyday_pick
from seed_residents s;

update public.profiles p
set availability_slots = case
  when e.pattern < 15 then null
  when e.pattern < 40 then 559240
  when e.pattern < 55 then 559240 | 267386880
  when e.pattern < 65 then 267386880
  when e.pattern < 75 then 268435455
  when e.pattern < 85 then 419430
  else e.grid % 268435455 + 1
end
from seed_extras e
where p.user_id = e.user_id;

insert into public.profile_contacts (user_id, phone)
select user_id, '+48000' || lpad(i::text, 6, '0')
from seed_extras
where phone_bucket < 7
on conflict (user_id) do nothing;

-- Everyday-help skills (S-22) for about 40% of residents: one skill, and for about 15% a second
-- one (when the two picks differ). Picked from the hashes above, like availability.
insert into public.profile_skills (user_id, skill_slug, level)
select e.user_id, k.slug, null
from seed_extras e
join (
  select sk.slug, (row_number() over (order by sk.sort))::integer - 1 as n
  from public.skills sk
  where sk.category_slug = 'codzienne'
) as k
  on k.n = e.everyday_pick % 9
  or (e.everyday_bucket < 15 and k.n = (e.everyday_pick / 9) % 9)
where e.everyday_bucket < 40
on conflict (user_id, skill_slug) do nothing;

-- Ready exercises around the seeded residents (crisis exercises migration). The coordinator panel
-- starts each with one click, as an exercise: break-glass is refused and no alert is ever sent.
-- The radii are chosen so the coverage section shows both covered skills and gaps.
insert into public.crisis_scenarios (slug, name_pl, crisis_type_slug, postcode, radius_km, reason, sort) values
  ('powodz-podgorze', 'Powódź w Podgórzu', 'powodz', '30-552', 2,
   'Ćwiczenie: wezbrana Wisła zalewa piwnice i parter budynków w Podgórzu, potrzebna ewakuacja.', 1),
  ('awaria-pradu-stare-miasto', 'Awaria prądu na Starym Mieście', 'awaria-pradu', '31-001', 2,
   'Ćwiczenie: rozległa awaria zasilania w centrum, nie działają windy i sygnalizacja świetlna.', 2),
  ('pozar-nowa-huta', 'Pożar w Nowej Hucie', 'pozar', '31-864', 5,
   'Ćwiczenie: pożar bloku mieszkalnego w Nowej Hucie, ewakuacja mieszkańców wyższych pięter.', 3),
  ('wypadek-masowy-krowodrza', 'Wypadek masowy na Krowodrzy', 'wypadek-masowy', '30-079', 1,
   'Ćwiczenie: zderzenie tramwaju z autobusem na Krowodrzy, wielu poszkodowanych na miejscu.', 4),
  ('upaly-krakow', 'Fala upałów w Krakowie', 'upaly-mroz', '31-001', 10,
   'Ćwiczenie: kilkudniowa fala upałów, potrzebne wsparcie dla osób starszych i samotnych.', 5)
on conflict (slug) do nothing;
