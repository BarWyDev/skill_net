-- Neighbour help requests guarantees (roadmap S-24): no client privileges on the tables or helpers,
-- the text rules (contact refused in the description and the note, allowed in the details),
-- eligibility and the 3-request limit, who sees a request (the skill, the 3×3 block, the k = 5
-- square, a move; never a pause), what the person asking reads of an offer (level, age band, note
-- and no account id), offering and its daily limit, accepting and the hand-over of the details,
-- both ways of undoing, the three clocks (14 days, 7 days of details, 30 days to erasure), one
-- renewal, and deletion.
-- Run with `npm run test:db`. Everything is rolled back at the end.

begin;
create extension if not exists pgtap with schema extensions;

select plan(139);

-- ---------------------------------------------------------------------------
-- Fixtures (as postgres)
-- ---------------------------------------------------------------------------

delete from public.profiles;
delete from public.skills_density_cells;
delete from public.skills_density_refreshes;
update public.skills_density_config set noise_amplitude = 0;

-- The 2 km square (EPSG:2180) of central Kraków. Fixture squares are offsets (dx, dy) from it.
create temp table base as
select
  floor(extensions.st_x(g) / 2000)::integer as sx,
  floor(extensions.st_y(g) / 2000)::integer as sy
from (
  select extensions.st_transform(extensions.st_setsrid(extensions.st_makepoint(19.9366, 50.0614), 4326), 2180) as g
) as k;

create temp table ids (name text primary key, user_id uuid not null);
create temp table request_ids (name text primary key, id uuid not null);
create temp table bulk (id uuid primary key);
grant select on ids, bulk to authenticated;
grant select, insert on request_ids to authenticated;

-- Adds a resident in square (dx, dy) with one named skill. Defaults: 30 days old, confirmed,
-- consented, located, location set before tracking, first aid at level 2.
create function pg_temp.person(
  p_name text,
  p_dx integer,
  p_dy integer,
  p_age interval default '30 days',
  p_moved interval default null,
  p_located boolean default true,
  p_skill text default 'pierwsza-pomoc',
  p_level integer default 2
) returns uuid
language plpgsql as $$
declare
  v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, created_at, email_confirmed_at)
  values (v_id, v_id || '@help.test.local', now() - p_age, now() - p_age);

  insert into public.consent_events (user_id, version, source) values (v_id, '2026-10-06', 'signup');

  insert into public.profiles (user_id, location_source, location, location_changed_at)
  select
    v_id,
    case when p_located then 'pin' end,
    case when p_located then
      extensions.st_transform(
        extensions.st_setsrid(
          extensions.st_makepoint((b.sx + p_dx) * 2000 + 250, (b.sy + p_dy) * 2000 + 250),
          2180
        ),
        4326
      )::extensions.geography
    end,
    case when p_moved is not null then now() - p_moved end
  from base b;

  insert into public.profile_skills (user_id, skill_slug, level) values (v_id, p_skill, p_level);

  if p_name is not null then
    insert into ids (name, user_id) values (p_name, v_id);
  end if;

  return v_id;
end;
$$;

create function pg_temp.crowd(p_dx integer, p_dy integer, p_n integer) returns void
language sql as $$
  select pg_temp.person(null, p_dx, p_dy) from generate_series(1, p_n)
$$;

create function pg_temp.uid(p_name text) returns uuid
language sql as $$
  select user_id from ids where name = p_name
$$;

create function pg_temp.rid(p_name text) returns uuid
language sql as $$
  select id from request_ids where name = p_name
$$;

-- The id of a helper's offer on a request. Security definer: clients cannot read help_offers, and
-- the person asking learns the id only from get_my_help_request_offers.
create function pg_temp.offer(p_request text, p_helper text) returns uuid
language sql security definer as $$
  select o.id
  from public.help_offers o
  where o.request_id = (select id from request_ids where name = p_request)
    and o.helper_id = (select user_id from ids where name = p_helper)
$$;

create function pg_temp.as_user(p_name text) returns void
language sql as $$
  select set_config(
    'request.jwt.claims',
    format('{"sub":"%s","role":"authenticated"}', (select user_id from ids where name = p_name)),
    true
  )
$$;

-- A day on the Warsaw calendar, as the read functions report dates.
create function pg_temp.day(p_offset interval) returns date
language sql as $$
  select ((now() + p_offset) at time zone 'Europe/Warsaw')::date
$$;

-- Square (0, 0), shown on the map (six residents in the crowd alone). R asks and holds only
-- `elektryk`. H, S and T hold first aid; W holds `elektryk`; Z holds the everyday skill `zakupy`,
-- which has no level. N is 10 days old; L has no location.
select pg_temp.crowd(0, 0, 6);
select pg_temp.person('R', 0, 0, p_skill => 'elektryk', p_level => 1);
select pg_temp.person('H', 0, 0, p_age => '60 days');
select pg_temp.person('S', 0, 0);
select pg_temp.person('T', 0, 0, p_level => 1);
select pg_temp.person('W', 0, 0, p_skill => 'elektryk');
select pg_temp.person('Z', 0, 0, p_age => '200 days', p_skill => 'zakupy', p_level => null);
select pg_temp.person('N', 0, 0, p_age => '10 days');
select pg_temp.person('L', 0, 0, p_located => false);
-- Square (1, 1), diagonal to R: G, two years old. (1, 0): M moved 3 days ago. (2, 0): C, two
-- squares from R.
select pg_temp.person('G', 1, 1, p_age => '800 days', p_level => 3);
select pg_temp.crowd(1, 1, 4);
select pg_temp.person('M', 1, 0, p_moved => '3 days');
select pg_temp.person('C', 2, 0);
-- Square (5, 5): D asks with only 3 neighbours, under k = 5. K views from the next square.
select pg_temp.person('D', 5, 5);
select pg_temp.crowd(5, 5, 3);
select pg_temp.person('K', 4, 5);

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------

select ok(
  not exists (
    select 1
    from unnest(array['anon', 'authenticated']) as r(role)
    cross join unnest(array['public.help_requests', 'public.help_offers']) as t(tbl)
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) as p(priv)
    where has_table_privilege(r.role, t.tbl, p.priv)
  ),
  'no_client_table_privileges: anon and authenticated hold nothing on help_requests or help_offers'
);

select ok(
  (select bool_and(c.relrowsecurity) from pg_class c
   where c.oid in ('public.help_requests'::regclass, 'public.help_offers'::regclass))
    and not exists (select 1 from pg_policies where schemaname = 'public' and tablename in ('help_requests', 'help_offers')),
  'rls_without_policies: both tables have RLS enabled and no policy'
);

select ok(
  not exists (
    select 1
    from unnest(array[
      'public.create_help_request(text, text, text)',
      'public.update_help_request(uuid, text, text)',
      'public.renew_help_request(uuid)',
      'public.close_help_request(uuid)',
      'public.delete_help_request(uuid)',
      'public.get_my_help_requests()',
      'public.get_my_help_request_offers()',
      'public.accept_help_offer(uuid)',
      'public.dismiss_help_offer(uuid)',
      'public.get_nearby_help_requests()',
      'public.offer_help(uuid, text)',
      'public.withdraw_help_offer(uuid)',
      'public.get_my_help_offers()'
    ]) as f(fn)
    where has_function_privilege('anon', f.fn, 'execute')
       or not has_function_privilege('authenticated', f.fn, 'execute')
       or (select pg_get_userbyid(p.proowner) <> 'postgres' or not p.prosecdef from pg_proc p where p.oid = f.fn::regprocedure)
  ),
  'rpcs_authenticated_only: every help RPC is a postgres-owned definer, executable by authenticated and never by anon'
);

select ok(
  not exists (
    select 1
    from unnest(array[
      'public.check_resident_text(text, integer, integer, text, boolean)',
      'public.check_course_text(text, integer, integer, text)',
      'public.help_request_ended_at(public.help_requests)',
      'public.help_request_hidden_reason(public.help_requests)',
      'public.help_request_visible_to(public.help_requests, uuid)',
      'public.help_open_count(uuid)',
      'public.help_offer_state(public.help_offers)',
      'public.purge_help_requests()'
    ]) as f(fn)
    cross join unnest(array['anon', 'authenticated']) as r(role)
    where has_function_privilege(r.role, f.fn, 'execute')
  ),
  'helpers_not_executable_by_clients: no client can execute a help helper or either text rule'
);

select ok(
  (select pg_get_userbyid(p.proowner) = 'postgres' and not p.prosecdef and p.pronargs = 4
   from pg_proc p where p.oid = 'public.check_course_text(text, integer, integer, text)'::regprocedure)
    and (select count(*) from pg_proc p where p.proname = 'check_course_text') = 1,
  'check_course_text_unchanged: same owner and signature, and no overload'
);
select throws_ok(
  $$ select public.check_course_text('Kurs, zadzwoń 600 100 200', 0, 500, 'meeting') $$,
  'P0001', 'meeting_contact', 'check_course_text_unchanged: it still refuses a phone number'
);
select is(
  public.check_course_text(E'  Kurs​  pierwszej\tpomocy ', 5, 80, 'title'),
  'Kurs pierwszej pomocy',
  'check_course_text_unchanged: it still normalises whitespace and invisible characters'
);
select is(
  public.check_resident_text(E'  tel.​ 600\t100 200,  ja@example.com ', 0, 500, 'help_details', true),
  'tel. 600 100 200, ja@example.com',
  'text_allow_contact: with the flag, a phone number and an email pass and the text is still normalised'
);

-- ---------------------------------------------------------------------------
-- Creating
-- ---------------------------------------------------------------------------

set local role authenticated;

select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select throws_ok(
  $$ select public.create_help_request('zakupy', 'Proszę o zrobienie zakupów w sobotę', null) $$,
  'P0001', 'not_authenticated', 'not_authenticated: a token without a user is refused'
);

select pg_temp.as_user('N');
select throws_ok(
  $$ select public.create_help_request('zakupy', 'Proszę o zrobienie zakupów w sobotę', null) $$,
  'P0001', 'help_too_new', 'create_requires_eligibility: account 10 days old'
);
select pg_temp.as_user('M');
select throws_ok(
  $$ select public.create_help_request('zakupy', 'Proszę o zrobienie zakupów w sobotę', null) $$,
  'P0001', 'help_recent_move', 'create_requires_eligibility: moved 3 days ago'
);
select pg_temp.as_user('L');
select throws_ok(
  $$ select public.create_help_request('zakupy', 'Proszę o zrobienie zakupów w sobotę', null) $$,
  'P0001', 'help_no_location', 'create_requires_eligibility: no location'
);

select pg_temp.as_user('R');
select throws_ok(
  $$ select public.create_help_request('nie-ma-takiej', 'Proszę o zrobienie zakupów w sobotę', null) $$,
  'P0001', 'help_skill_unknown', 'create_unknown_skill'
);
select throws_ok(
  $$ select public.create_help_request('zakupy', 'Za krótki opis', null) $$,
  'P0001', 'help_description_invalid', 'text_bounds: a description under 20 characters is refused'
);
select throws_ok(
  $$ select public.create_help_request('zakupy', repeat('a', 501), null) $$,
  'P0001', 'help_description_invalid', 'text_bounds: a description over 500 characters is refused'
);
select throws_ok(
  $$ select public.create_help_request('zakupy', 'Proszę o zakupy, zadzwoń 600 100 200', null) $$,
  'P0001', 'help_description_contact', 'text_rejects_contact: a phone number in the description'
);
select throws_ok(
  $$ select public.create_help_request('zakupy', 'Proszę o zrobienie zakupów w sobotę', repeat('a', 501)) $$,
  'P0001', 'help_details_invalid', 'text_bounds: details over 500 characters are refused'
);

select lives_ok(
  $$
    insert into request_ids values
      ('r1', public.create_help_request('pierwsza-pomoc', 'Potrzebuję pomocy przy opatrunku po zabiegu', 'Klatka B, sobota 10:00, tel. 600 100 200, ja@example.com')),
      ('r2', public.create_help_request('zakupy', 'Proszę o zrobienie zakupów w sobotę rano', null)),
      ('r3', public.create_help_request('pierwsza-pomoc', 'Trzecia prośba o pomoc przy opatrunku', '   '))
  $$,
  'create_help_request: a resident asks for skills they do not hold, three times'
);
select results_eq(
  $$ select details, expires_on, renewed, is_closed, is_expired, erase_on, hidden_reason
     from public.get_my_help_requests() where id = pg_temp.rid('r1') $$,
  $$ values ('Klatka B, sobota 10:00, tel. 600 100 200, ja@example.com'::text, pg_temp.day('14 days'),
             false, false, false, null::date, null::text) $$,
  'create_help_request: a phone number and an email are kept in the details; open for 14 days'
);
select is(
  (select details from public.get_my_help_requests() where id = pg_temp.rid('r3')),
  null::text,
  'text_optional_empty: empty details are null'
);
select throws_ok(
  $$ select public.create_help_request('zakupy', 'Czwarta prośba, tym razem o zakupy', null) $$,
  'P0001', 'help_limit_reached', 'open_request_limit: a fourth open request is refused'
);
select lives_ok(
  $$ select public.close_help_request(pg_temp.rid('r3')) $$,
  'close_help_request: the person asking closes a request'
);
select lives_ok(
  $$
    insert into request_ids values
      ('r4', public.create_help_request('elektryk', 'Gniazdko w kuchni iskrzy, proszę o pomoc', null))
  $$,
  'open_request_limit: a closed request frees a place'
);

select pg_temp.as_user('D');
select lives_ok(
  $$
    insert into request_ids values
      ('d1', public.create_help_request('pierwsza-pomoc', 'Prośba o pomoc w rzadkim kwadracie', null))
  $$,
  'create_help_request: a resident in a sparse square can still ask'
);

-- ---------------------------------------------------------------------------
-- Who sees a request
-- ---------------------------------------------------------------------------

select pg_temp.as_user('H');
select set_eq(
  $$ select id from public.get_nearby_help_requests() $$,
  $$ select id from request_ids where name = 'r1' $$,
  'nearby_same_square: H holds the skill and sees exactly r1: not the closed r3, not other skills'
);
select results_eq(
  $$ select skill_slug, category_slug, description, expires_on, offer_state, reported, cell ->> 'type'
     from public.get_nearby_help_requests() $$,
  $$ values ('pierwsza-pomoc'::text, 'medyczne'::text, 'Potrzebuję pomocy przy opatrunku po zabiegu'::text,
             pg_temp.day('14 days'), null::text, false, 'Polygon'::text) $$,
  'nearby_row: the skill and its category as slugs, the description, the last day and the square'
);

select pg_temp.as_user('G');
select set_eq(
  $$ select id from public.get_nearby_help_requests() $$,
  $$ select id from request_ids where name = 'r1' $$,
  'nearby_diagonal_square: G, one square away diagonally, sees r1'
);

select pg_temp.as_user('W');
select set_eq(
  $$ select id from public.get_nearby_help_requests() $$,
  $$ select id from request_ids where name = 'r4' $$,
  'nearby_needs_the_skill: W holds another skill and sees only the request for that one'
);

select pg_temp.as_user('Z');
select set_eq(
  $$ select id from public.get_nearby_help_requests() $$,
  $$ select id from request_ids where name = 'r2' $$,
  'nearby_everyday_skill: an everyday skill follows the same rule'
);

select pg_temp.as_user('C');
select is_empty(
  $$ select id from public.get_nearby_help_requests() $$,
  'nearby_two_away_hidden: C, two squares away, sees nothing'
);

select pg_temp.as_user('M');
select is_empty(
  $$ select id from public.get_nearby_help_requests() $$,
  'nearby_recent_move: a viewer who moved 3 days ago sees nothing'
);

select pg_temp.as_user('R');
select is_empty(
  $$ select id from public.get_nearby_help_requests() where id in (select id from request_ids) $$,
  'own_request_excluded: the person asking does not see their own requests among nearby ones'
);

select pg_temp.as_user('K');
select is_empty(
  $$ select id from public.get_nearby_help_requests() $$,
  'square_below_k_hidden: a request in a square with 4 residents is not listed'
);
select pg_temp.as_user('D');
select is(
  (select hidden_reason from public.get_my_help_requests() where id = pg_temp.rid('d1')),
  'square_hidden',
  'square_below_k_hidden: the person asking is told why'
);

select set_eq(
  $$
    select t.name
    from pg_proc p
    cross join lateral unnest(p.proargnames, p.proargmodes) as t(name, mode)
    where p.oid = 'public.get_nearby_help_requests()'::regprocedure and t.mode = 't'
  $$,
  $$ values ('id'), ('skill_slug'), ('category_slug'), ('description'), ('cell'), ('expires_on'),
            ('offer_state'), ('reported') $$,
  'nearby_columns: no requester, details, count of offers or creation date'
);
select set_eq(
  $$
    select t.name
    from pg_proc p
    cross join lateral unnest(p.proargnames, p.proargmodes) as t(name, mode)
    where p.oid = 'public.get_my_help_request_offers()'::regprocedure and t.mode = 't'
  $$,
  $$ values ('offer_id'), ('request_id'), ('state'), ('skill_level'), ('account_age'), ('note'), ('reported') $$,
  'offer_columns: the person asking gets no helper id, square or date'
);
select set_eq(
  $$
    select t.name
    from pg_proc p
    cross join lateral unnest(p.proargnames, p.proargmodes) as t(name, mode)
    where p.oid = 'public.get_my_help_offers()'::regprocedure and t.mode = 't'
  $$,
  $$ values ('request_id'), ('skill_slug'), ('category_slug'), ('description'), ('note'), ('state'),
            ('request_ended'), ('details'), ('details_until'), ('moderation'), ('removed_reason'), ('reported') $$,
  'my_offer_columns: the helper gets no requester id and no square'
);
select ok(
  not exists (
    select 1
    from pg_proc p
    cross join lateral unnest(p.proargnames, p.proargmodes, p.proallargtypes) as t(name, mode, typ)
    where p.proname in (
        'get_my_help_requests', 'get_my_help_request_offers', 'get_nearby_help_requests', 'get_my_help_offers'
      )
      and t.mode = 't'
      and t.typ = 'uuid'::regtype
      and t.name not in ('id', 'request_id', 'offer_id')
  ),
  'no_account_id: the only uuid columns any list returns are request and offer ids'
);

-- ---------------------------------------------------------------------------
-- Offering
-- ---------------------------------------------------------------------------

select pg_temp.as_user('H');
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), 'Chętnie, zadzwoń 600 100 200') $$,
  'P0001', 'offer_note_contact', 'text_rejects_contact: a phone number in the note'
);
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), repeat('a', 201)) $$,
  'P0001', 'offer_note_invalid', 'text_bounds: a note over 200 characters is refused'
);
select throws_ok(
  $$ select public.offer_help(gen_random_uuid(), null) $$,
  'P0001', 'help_not_found', 'offer_unknown_request'
);

select pg_temp.as_user('R');
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), null) $$,
  'P0001', 'help_own', 'offer_own_request'
);
select pg_temp.as_user('C');
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), null) $$,
  'P0001', 'help_not_found', 'offer_not_visible_is_not_found: two squares away'
);
select pg_temp.as_user('W');
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), null) $$,
  'P0001', 'help_not_found', 'offer_not_visible_is_not_found: without the skill'
);

select pg_temp.as_user('H');
select lives_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), '  Mogę w sobotę   rano ') $$,
  'offer_help: H offers with a note'
);
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), null) $$,
  'P0001', 'help_already_offered', 'offer_twice: a second offer on the same request is refused'
);
select is(
  (select offer_state from public.get_nearby_help_requests() where id = pg_temp.rid('r1')),
  'waiting',
  'nearby_offer_state: the helper sees their own offer on the request'
);
select results_eq(
  $$ select note, state, request_ended, details, details_until, moderation, removed_reason, reported
     from public.get_my_help_offers() where request_id = pg_temp.rid('r1') $$,
  $$ values ('Mogę w sobotę rano'::text, 'waiting'::text, false, null::text, null::date, null::text, null::text, false) $$,
  'details_waiting: a waiting helper gets no details'
);

select pg_temp.as_user('G');
select lives_ok($$ select public.offer_help(pg_temp.rid('r1'), null) $$, 'offer_help: G offers without a note');
select pg_temp.as_user('Z');
select lives_ok(
  $$ select public.offer_help(pg_temp.rid('r2'), 'Robię zakupy w każdy piątek') $$,
  'offer_help: Z offers on the everyday request'
);

-- ---------------------------------------------------------------------------
-- What the person asking reads
-- ---------------------------------------------------------------------------

select pg_temp.as_user('R');
select results_eq(
  $$ select request_id, state, skill_level, account_age, note, reported
     from public.get_my_help_request_offers() where offer_id = pg_temp.offer('r1', 'H') $$,
  $$ values (pg_temp.rid('r1'), 'waiting'::text, 2::smallint, 'under_3_months'::text, 'Mogę w sobotę rano'::text, false) $$,
  'offer_for_requester: level 2, an account 2 months old, the normalised note'
);
select results_eq(
  $$ select state, skill_level, account_age, note
     from public.get_my_help_request_offers() where offer_id = pg_temp.offer('r1', 'G') $$,
  $$ values ('waiting'::text, 3::smallint, 'over_1_year'::text, null::text) $$,
  'offer_for_requester: an account 2 years old, no note'
);
select results_eq(
  $$ select state, skill_level, account_age, note
     from public.get_my_help_request_offers() where offer_id = pg_temp.offer('r2', 'Z') $$,
  $$ values ('waiting'::text, null::smallint, 'under_1_year'::text, 'Robię zakupy w każdy piątek'::text) $$,
  'offer_for_requester: an everyday skill has no level; an account 6 months old'
);
select results_eq(
  $$ select waiting_count, accepted_count from public.get_my_help_requests() where id = pg_temp.rid('r1') $$,
  $$ values (2, 0) $$,
  'offer_counts: two waiting offers on r1'
);

-- ---------------------------------------------------------------------------
-- Accepting and the details
-- ---------------------------------------------------------------------------

select throws_ok(
  $$ select public.accept_help_offer(pg_temp.offer('r2', 'Z')) $$,
  'P0001', 'help_details_required', 'accept_needs_details: refused while the details are empty'
);
select pg_temp.as_user('W');
select throws_ok(
  $$ select public.accept_help_offer(pg_temp.offer('r1', 'H')) $$,
  'P0001', 'help_offer_not_found', 'foreign_offer_not_found: accepting an offer on someone else''s request'
);
select throws_ok(
  $$ select public.dismiss_help_offer(pg_temp.offer('r1', 'H')) $$,
  'P0001', 'help_offer_not_found', 'foreign_offer_not_found: dismissing an offer on someone else''s request'
);

select pg_temp.as_user('R');
select lives_ok(
  $$ select public.accept_help_offer(pg_temp.offer('r1', 'H')) $$,
  'accept_help_offer: the person asking accepts H'
);
select throws_ok(
  $$ select public.accept_help_offer(pg_temp.offer('r1', 'H')) $$,
  'P0001', 'help_offer_not_found', 'accept_twice: only a waiting offer can be accepted'
);

select pg_temp.as_user('H');
select results_eq(
  $$ select state, details, details_until from public.get_my_help_offers() where request_id = pg_temp.rid('r1') $$,
  $$ values ('accepted'::text, 'Klatka B, sobota 10:00, tel. 600 100 200, ja@example.com'::text, pg_temp.day('21 days')) $$,
  'details_accepted: the accepted helper reads the details, shown until 7 days after the end'
);
select pg_temp.as_user('G');
select is(
  (select details from public.get_my_help_offers() where request_id = pg_temp.rid('r1')),
  null::text,
  'details_waiting: another helper, still waiting, gets nothing'
);

select pg_temp.as_user('R');
select lives_ok(
  $$ select public.accept_help_offer(pg_temp.offer('r1', 'G')) $$,
  'accept_help_offer: a second helper is accepted later'
);
select pg_temp.as_user('G');
select is(
  (select details from public.get_my_help_offers() where request_id = pg_temp.rid('r1')),
  'Klatka B, sobota 10:00, tel. 600 100 200, ja@example.com',
  'details_accepted: the second helper reads the same details'
);

select pg_temp.as_user('R');
select results_eq(
  $$ select waiting_count, accepted_count from public.get_my_help_requests() where id = pg_temp.rid('r1') $$,
  $$ values (0, 2) $$,
  'offer_counts: two accepted offers on r1'
);
select results_eq(
  $$ select state from public.get_my_help_request_offers() where request_id = pg_temp.rid('r1') $$,
  $$ values ('accepted'::text), ('accepted'::text) $$,
  'offer_for_requester: accepted offers stay in the list'
);
select throws_ok(
  $$ select public.update_help_request(pg_temp.rid('r1'), 'Potrzebuję pomocy przy opatrunku po zabiegu', '  ') $$,
  'P0001', 'help_details_required', 'details_kept: emptying the details with an accepted offer is refused'
);

-- ---------------------------------------------------------------------------
-- Undoing
-- ---------------------------------------------------------------------------

select pg_temp.as_user('C');
select throws_ok(
  $$ select public.withdraw_help_offer(pg_temp.rid('r1')) $$,
  'P0001', 'help_offer_not_found', 'withdraw_without_offer'
);

select pg_temp.as_user('H');
select lives_ok($$ select public.withdraw_help_offer(pg_temp.rid('r1')) $$, 'withdraw_help_offer: H resigns after acceptance');
select results_eq(
  $$ select state, details from public.get_my_help_offers() where request_id = pg_temp.rid('r1') $$,
  $$ values ('resigned'::text, null::text) $$,
  'details_resigned: a helper who resigned no longer reads the details'
);
select throws_ok(
  $$ select public.withdraw_help_offer(pg_temp.rid('r1')) $$,
  'P0001', 'help_offer_not_found', 'withdraw_twice'
);
select pg_temp.as_user('R');
select is(
  (select state from public.get_my_help_request_offers() where offer_id = pg_temp.offer('r1', 'H')),
  'resigned',
  'resignation_shown: the person asking sees that the helper resigned'
);

select pg_temp.as_user('H');
select lives_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), 'Jednak mogę, w niedzielę') $$,
  'offer_again: a helper who resigned may offer again'
);
select pg_temp.as_user('R');
select results_eq(
  $$ select state, note from public.get_my_help_request_offers() where offer_id = pg_temp.offer('r1', 'H') $$,
  $$ values ('waiting'::text, 'Jednak mogę, w niedzielę'::text) $$,
  'offer_again: the offer is waiting again, with the new note'
);

select pg_temp.as_user('Z');
select lives_ok($$ select public.withdraw_help_offer(pg_temp.rid('r2')) $$, 'withdraw_help_offer: Z withdraws a waiting offer');
select is_empty(
  $$ select 1 from public.get_my_help_offers() where request_id = pg_temp.rid('r2') $$,
  'withdrawn_left_out: a withdrawn offer leaves the helper''s list'
);
select pg_temp.as_user('R');
select is_empty(
  $$ select 1 from public.get_my_help_request_offers() where request_id = pg_temp.rid('r2') $$,
  'withdrawn_left_out: and the list of the person asking'
);
select pg_temp.as_user('Z');
select lives_ok(
  $$ select public.offer_help(pg_temp.rid('r2'), null) $$,
  'offer_again: a helper who withdrew may offer again'
);

select pg_temp.as_user('R');
select lives_ok(
  $$ select public.dismiss_help_offer(pg_temp.offer('r1', 'G')) $$,
  'dismiss_help_offer: the person asking takes G''s acceptance back'
);
select is_empty(
  $$ select 1 from public.get_my_help_request_offers() where offer_id = pg_temp.offer('r1', 'G') $$,
  'dismissed_left_out: a dismissed offer leaves the list of the person asking'
);
select throws_ok(
  $$ select public.dismiss_help_offer(pg_temp.offer('r1', 'G')) $$,
  'P0001', 'help_offer_not_found', 'dismiss_twice'
);
select pg_temp.as_user('G');
select results_eq(
  $$ select state, details from public.get_my_help_offers() where request_id = pg_temp.rid('r1') $$,
  $$ values ('dismissed'::text, null::text) $$,
  'taken_back_shown: the helper sees the offer was not taken and reads no details'
);
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), null) $$,
  'P0001', 'help_offer_closed', 'offer_after_dismissal: a dismissed helper cannot offer again'
);
select throws_ok(
  $$ select public.withdraw_help_offer(pg_temp.rid('r1')) $$,
  'P0001', 'help_offer_not_found', 'withdraw_after_dismissal'
);

select pg_temp.as_user('R');
select lives_ok(
  $$ select public.accept_help_offer(pg_temp.offer('r1', 'H')) $$,
  'accept_help_offer: H is accepted again'
);

-- ---------------------------------------------------------------------------
-- The helper drops the skill; pause
-- ---------------------------------------------------------------------------

reset role;
delete from public.profile_skills where user_id = pg_temp.uid('H');
set local role authenticated;

select pg_temp.as_user('R');
select results_eq(
  $$ select state, skill_level from public.get_my_help_request_offers() where offer_id = pg_temp.offer('r1', 'H') $$,
  $$ values ('accepted'::text, null::smallint) $$,
  'skill_dropped: the offer stays, with no level'
);
select pg_temp.as_user('H');
select is_empty(
  $$ select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('r1') $$,
  'skill_dropped: the request leaves that helper''s nearby list'
);
select is(
  (select details from public.get_my_help_offers() where request_id = pg_temp.rid('r1')),
  'Klatka B, sobota 10:00, tel. 600 100 200, ja@example.com',
  'skill_dropped: the accepted helper still reads the details'
);

reset role;
insert into public.profile_skills (user_id, skill_slug, level) values (pg_temp.uid('H'), 'pierwsza-pomoc', 2);
update public.profiles set paused_at = now() where user_id in (pg_temp.uid('R'), pg_temp.uid('H'));
select public.refresh_skills_density(null);
set local role authenticated;

select pg_temp.as_user('S');
select ok(
  exists (select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('r1')),
  'pause_hides_nothing: a paused resident''s request stays visible in a square above the threshold'
);
select pg_temp.as_user('R');
select is(
  (select hidden_reason from public.get_my_help_requests() where id = pg_temp.rid('r1')),
  null::text,
  'pause_hides_nothing: the person asking sees no hidden reason'
);
select is(
  (select state from public.get_my_help_request_offers() where offer_id = pg_temp.offer('r1', 'H')),
  'accepted',
  'pause_hides_nothing: a paused helper''s offer stays in the list'
);

reset role;
update public.profiles set paused_at = null, paused_until = null where user_id in (pg_temp.uid('R'), pg_temp.uid('H'));
set local role authenticated;

-- ---------------------------------------------------------------------------
-- Editing, and other residents' requests
-- ---------------------------------------------------------------------------

select pg_temp.as_user('R');
select public.update_help_request(
  pg_temp.rid('r1'),
  '  Potrzebuję pomocy   przy opatrunku po zabiegu ',
  'Klatka B, sobota 10:00, tel. 600 100 200, ja@example.com'
);
reset role;
select is(
  (select content_changed_at from public.help_requests where id = pg_temp.rid('r1')),
  null::timestamptz,
  'content_changed_at: saving the same text, differently spaced, does not stamp it'
);
set local role authenticated;
select public.update_help_request(
  pg_temp.rid('r1'),
  'Potrzebuję pomocy przy zmianie opatrunku',
  'Klatka B, sobota 10:00, tel. 600 100 200, ja@example.com'
);
reset role;
select ok(
  (select content_changed_at is not null and description = 'Potrzebuję pomocy przy zmianie opatrunku'
   from public.help_requests where id = pg_temp.rid('r1')),
  'content_changed_at: a new description stamps it'
);
set local role authenticated;

select pg_temp.as_user('H');
select throws_ok(
  $$ select public.update_help_request(pg_temp.rid('r1'), 'Próba zmiany cudzej prośby o pomoc', null) $$,
  'P0001', 'help_not_found', 'foreign_request_not_found: update'
);
select throws_ok(
  $$ select public.renew_help_request(pg_temp.rid('r1')) $$,
  'P0001', 'help_not_found', 'foreign_request_not_found: renew'
);
select throws_ok(
  $$ select public.close_help_request(pg_temp.rid('r1')) $$,
  'P0001', 'help_not_found', 'foreign_request_not_found: close'
);
select throws_ok(
  $$ select public.delete_help_request(pg_temp.rid('r1')) $$,
  'P0001', 'help_not_found', 'foreign_request_not_found: delete'
);

-- ---------------------------------------------------------------------------
-- Moderation columns (set by hand here; the reports migration writes them)
-- ---------------------------------------------------------------------------

select pg_temp.as_user('R');
select public.update_help_request(pg_temp.rid('r2'), 'Proszę o zrobienie zakupów w sobotę rano', 'Sklep na rogu, piątek 17:00');
reset role;
update public.help_requests set reports_hidden_at = now() where id = pg_temp.rid('r2');
set local role authenticated;

select pg_temp.as_user('Z');
select is_empty(
  $$ select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('r2') $$,
  'reports_pending: the request leaves the neighbours'' list'
);
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('r2'), null) $$,
  'P0001', 'help_not_found', 'reports_pending: no new offer'
);
select pg_temp.as_user('R');
select results_eq(
  $$ select hidden_reason, moderation_reasons, awaiting_review from public.get_my_help_requests() where id = pg_temp.rid('r2') $$,
  $$ values ('reports_pending'::text, '{}'::text[], false) $$,
  'reports_pending: the person asking is told, with the reasons of the undecided reports'
);
select lives_ok(
  $$ select public.accept_help_offer(pg_temp.offer('r2', 'Z')) $$,
  'reports_pending: a waiting offer can still be accepted'
);
select pg_temp.as_user('Z');
select results_eq(
  $$ select state, details, moderation from public.get_my_help_offers() where request_id = pg_temp.rid('r2') $$,
  $$ values ('accepted'::text, 'Sklep na rogu, piątek 17:00'::text, 'reports_pending'::text) $$,
  'reports_pending: the accepted helper still reads the details'
);

reset role;
update public.help_requests
set reports_hidden_at = null, operator_hidden_at = now(), operator_hidden_reason = 'unsafe'
where id = pg_temp.rid('r2');
set local role authenticated;

select results_eq(
  $$ select state, details, details_until, moderation from public.get_my_help_offers() where request_id = pg_temp.rid('r2') $$,
  $$ values ('accepted'::text, null::text, null::date, 'operator_hidden'::text) $$,
  'operator_hidden: the accepted helper loses the details'
);
select pg_temp.as_user('R');
select results_eq(
  $$ select hidden_reason, moderation_reasons from public.get_my_help_requests() where id = pg_temp.rid('r2') $$,
  $$ values ('operator_hidden'::text, array['unsafe']) $$,
  'operator_hidden: the person asking is told, with the operator''s reason'
);

reset role;
update public.help_requests set operator_hidden_at = null, operator_hidden_reason = null where id = pg_temp.rid('r2');

-- ---------------------------------------------------------------------------
-- Daily limit of offers
-- ---------------------------------------------------------------------------

with r as (
  insert into public.help_requests (requester_id, skill_slug, description, expires_at)
  select pg_temp.uid('W'), 'pierwsza-pomoc', 'Prośba numer ' || g || ' o pierwszą pomoc', now() + interval '14 days'
  from generate_series(1, 11) as g
  returning id
)
insert into bulk (id) select id from r;
set local role authenticated;

select pg_temp.as_user('T');
select lives_ok(
  $$ select public.offer_help(id, null) from (select id from bulk order by id limit 10) as b $$,
  'offer_rate_limit: 10 offers within 24 hours pass'
);
select throws_ok(
  $$ select public.offer_help((select id from bulk order by id offset 10 limit 1), null) $$,
  'P0001', 'help_offer_rate_limited', 'offer_rate_limit: the 11th within 24 hours is refused'
);
select public.withdraw_help_offer((select id from bulk order by id limit 1));
select throws_ok(
  $$ select public.offer_help((select id from bulk order by id limit 1), null) $$,
  'P0001', 'help_offer_rate_limited', 'offer_rate_limit: a withdrawn offer still counts'
);

reset role;
delete from public.help_requests where id in (select id from bulk);
set local role authenticated;

-- ---------------------------------------------------------------------------
-- Time: 14 days, 7 days of details, one renewal
-- ---------------------------------------------------------------------------

select pg_temp.as_user('S');
select lives_ok($$ select public.offer_help(pg_temp.rid('r1'), null) $$, 'offer_help: S offers on r1');

reset role;
update public.help_requests
set created_at = now() - interval '13 days', expires_at = now() + interval '1 day'
where id = pg_temp.rid('r1');
set local role authenticated;
select ok(
  exists (select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('r1')),
  'expiry: at 13 days the request is listed'
);

reset role;
update public.help_requests
set created_at = now() - interval '15 days', expires_at = now() - interval '1 day'
where id = pg_temp.rid('r1');
set local role authenticated;
select is_empty(
  $$ select 1 from public.get_nearby_help_requests() where id = pg_temp.rid('r1') $$,
  'expiry: at 15 days it is not'
);
select throws_ok(
  $$ select public.offer_help(pg_temp.rid('r1'), null) $$,
  'P0001', 'help_not_found', 'expiry: no offer on an expired request'
);

select pg_temp.as_user('R');
select results_eq(
  $$ select hidden_reason, is_closed, is_expired, erase_on from public.get_my_help_requests() where id = pg_temp.rid('r1') $$,
  $$ values ('expired'::text, false, true, pg_temp.day('29 days')) $$,
  'expiry: the person asking sees expired and the day of erasure, 30 days after the end'
);
select throws_ok(
  $$ select public.accept_help_offer(pg_temp.offer('r1', 'S')) $$,
  'P0001', 'help_not_open', 'expiry: accepting on an expired request is refused'
);
select throws_ok(
  $$ select public.close_help_request(pg_temp.rid('r1')) $$,
  'P0001', 'help_not_found', 'expiry: an ended request cannot be closed'
);
select throws_ok(
  $$ select public.update_help_request(pg_temp.rid('r1'), 'Potrzebuję pomocy przy zmianie opatrunku', 'Nowe szczegóły') $$,
  'P0001', 'help_not_found', 'expiry: an ended request cannot be edited'
);

reset role;
update public.help_requests set expires_at = now() - interval '6 days' where id = pg_temp.rid('r1');
set local role authenticated;
select pg_temp.as_user('H');
select results_eq(
  $$ select state, request_ended, details, details_until from public.get_my_help_offers() where request_id = pg_temp.rid('r1') $$,
  $$ values ('accepted'::text, true, 'Klatka B, sobota 10:00, tel. 600 100 200, ja@example.com'::text, pg_temp.day('1 day')) $$,
  'details_after_end: an accepted helper reads the details 6 days after the end'
);

reset role;
update public.help_requests set expires_at = now() - interval '8 days' where id = pg_temp.rid('r1');
set local role authenticated;
select results_eq(
  $$ select state, request_ended, details, details_until from public.get_my_help_offers() where request_id = pg_temp.rid('r1') $$,
  $$ values ('accepted'::text, true, null::text, null::date) $$,
  'details_after_end: and not 8 days after'
);
select lives_ok(
  $$ select public.withdraw_help_offer(pg_temp.rid('r1')) $$,
  'withdraw_help_offer: a helper can still resign after the request ended'
);

reset role;
update public.help_requests
set created_at = now() - interval '10 days', expires_at = now() + interval '4 days'
where id = pg_temp.rid('r2');
set local role authenticated;

select pg_temp.as_user('R');
select lives_ok($$ select public.renew_help_request(pg_temp.rid('r2')) $$, 'renew_help_request: renewed on day 10');
select results_eq(
  $$ select expires_on, renewed from public.get_my_help_requests() where id = pg_temp.rid('r2') $$,
  $$ values (pg_temp.day('18 days'), true) $$,
  'renew_help_request: 14 days are added to the current end, so the last day is day 28'
);
select throws_ok(
  $$ select public.renew_help_request(pg_temp.rid('r2')) $$,
  'P0001', 'help_already_renewed', 'renew_once: a second renewal is refused'
);
select throws_ok(
  $$ select public.renew_help_request(pg_temp.rid('r3')) $$,
  'P0001', 'help_closed', 'renew_closed: a closed request cannot be renewed'
);

-- R now has r2 and r4 open, r1 expired and r3 closed.
select lives_ok(
  $$
    insert into request_ids values
      ('r5', public.create_help_request('zakupy', 'Piąta prośba, tym razem o zakupy w aptece', null))
  $$,
  'open_request_limit: an expired request does not count'
);
select throws_ok(
  $$ select public.renew_help_request(pg_temp.rid('r1')) $$,
  'P0001', 'help_limit_reached', 'renew_expired: refused with three other requests open'
);
select public.close_help_request(pg_temp.rid('r5'));
select lives_ok(
  $$ select public.renew_help_request(pg_temp.rid('r1')) $$,
  'renew_expired: with a free place, an expired request is renewed'
);
select results_eq(
  $$ select hidden_reason, is_expired, expires_on, erase_on from public.get_my_help_requests() where id = pg_temp.rid('r1') $$,
  $$ values (null::text, false, pg_temp.day('14 days'), null::date) $$,
  'renew_expired: it is open again, for 14 days from now'
);
select pg_temp.as_user('S');
select is(
  (select offer_state from public.get_nearby_help_requests() where id = pg_temp.rid('r1')),
  'waiting',
  'renew_expired: the request is back on the neighbours'' list, with the offer made before'
);

-- ---------------------------------------------------------------------------
-- Erasure: 30 days after the end, and deletion by the person asking
-- ---------------------------------------------------------------------------

select pg_temp.as_user('W');
select lives_ok($$ select public.offer_help(pg_temp.rid('r4'), 'Znam się na instalacjach') $$, 'offer_help: W offers on r4');

reset role;
update public.help_requests set closed_at = now() - interval '29 days' where id = pg_temp.rid('r3');
update public.help_requests
set created_at = now() - interval '45 days', expires_at = now() - interval '31 days'
where id = pg_temp.rid('r4');
set local role authenticated;

select is_empty(
  $$ select 1 from public.get_my_help_offers() where request_id = pg_temp.rid('r4') $$,
  'erase_after_30_days: a request ended 31 days ago is absent from the helper''s offers'
);
select pg_temp.as_user('R');
select is_empty(
  $$ select 1 from public.get_my_help_request_offers() where request_id = pg_temp.rid('r4') $$,
  'erase_after_30_days: and from the offers of the person asking'
);
select throws_ok(
  $$ select public.renew_help_request(pg_temp.rid('r4')) $$,
  'P0001', 'help_not_found', 'erase_after_30_days: it cannot be renewed'
);
reset role;
select is(
  (select count(*) from public.help_requests where id = pg_temp.rid('r4')),
  1::bigint,
  'erase_after_30_days: those lists ignore the row before any purge has run'
);
set local role authenticated;

select set_eq(
  $$ select id, erase_on from public.get_my_help_requests() $$,
  $$ values (pg_temp.rid('r1'), null::date),
            (pg_temp.rid('r2'), null::date),
            (pg_temp.rid('r3'), pg_temp.day('1 day')),
            (pg_temp.rid('r5'), pg_temp.day('30 days')) $$,
  'erase_after_30_days: a request ended 29 days ago remains for its owner; the one ended 31 days ago does not'
);
reset role;
select is(
  (select count(*) from public.help_requests where id = pg_temp.rid('r4'))
    + (select count(*) from public.help_offers where request_id = pg_temp.rid('r4')),
  0::bigint,
  'erase_after_30_days: the next list call deleted the request with its offers'
);

select is(
  (select count(*) from public.help_offers where request_id = pg_temp.rid('r1')),
  3::bigint,
  'delete_help_request: before the deletion, r1 holds the offers of H, G and S'
);
set local role authenticated;
select lives_ok($$ select public.delete_help_request(pg_temp.rid('r1')) $$, 'delete_help_request: the person asking deletes r1');
select throws_ok(
  $$ select public.delete_help_request(pg_temp.rid('r1')) $$,
  'P0001', 'help_not_found', 'delete_help_request: a deleted request is not found'
);
select pg_temp.as_user('S');
select is_empty(
  $$ select 1 from public.get_my_help_offers() where request_id = pg_temp.rid('r1') $$,
  'delete_help_request: the offer leaves the helper''s list'
);
reset role;
select is(
  (select count(*) from public.help_requests where id = pg_temp.rid('r1'))
    + (select count(*) from public.help_offers where request_id = pg_temp.rid('r1')),
  0::bigint,
  'delete_help_request: the request and its offers are gone'
);

-- ---------------------------------------------------------------------------
-- Consent version
-- ---------------------------------------------------------------------------

select is(
  (select count(*) from public.consent_versions where version = '2026-11-30' and retired_at is null),
  1::bigint,
  'consent_version: the version for the help-requests notice is published'
);

select * from finish();
rollback;
